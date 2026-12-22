#!/usr/bin/env python3
"""Generates the GAEB DA XML syntax model from tools/schema/out/gaeb-merged.json
(written by merge-gaeb.py):

  source/LandrixGaebXmlModel.pas   one class per schema type with element or
                                   simple content, typed lists, group classes
  source/LandrixGaebXmlCodes.pas   Pascal enums for enumerated simple types
                                   with conversion from and to the codes
  source/LandrixGaebXmlReader.pas  reader on the pull reader of LandrixXml
                                   (context in LandrixGaebXmlReadBase)
  source/LandrixGaebXmlProfiles.pas slots per target and class: allowed
                                   members, child rows, fraction digits
  source/LandrixGaebXmlWriter.pas  writer on the streaming writer of
                                   LandrixXml (context in LandrixGaebXmlWriteBase)
  source/LandrixGaebXmlGrammar.pas types, attributes, simple types and one
                                   DFA per content model of every published
                                   context, for the check (stage 2)

Only published contexts (3.2, 3.3, 3.4) make it into the units; members that
exist only in unpublished contexts are left out (plan, decisions of
21.10.2026).

The contexts have one of two root types: tgGAEB (bill of quantities, DA 80
to 87) and tgGAEBQD (quantity determination, DA 31). Each root gets a class
tree of its own; types both use (addresses, catalogues, take-off rows) are
one class. Reader, writer and comparison have entry points per root
(ROOT_SUFFIX), and only classes a root reaches are written.

Mapping (plan 7.1 to 7.4, decisions of 21.10.2026):
- complex type          -> class TLandrixGaebXml<Name> (TLandrixGaebXmlNode);
                           single complex children are created on first
                           access (never nil), HasX tells presence without
                           creating; repeated ones are typed owning lists
- repeated choice       -> Children (TLandrixGaebXmlNodeList, document order)
                           with AddX helpers per element
- repeated sequence with a mandatory member -> group class in a typed list
- bounded decimal       -> TLandrixGaebDecimal; tgDecimal -> TLandrixGaebDecimalText
- any other simple type -> TLandrixGaebString, lexical text, '' = absent
- tgImage               -> Base64 text as UTF-8 bytes (never UTF-16)

Names come from tools/schema/names.json (committed). A name the table does
not hold stops the generator; --update-names adds the missing names by the
default rules and removes names that are no longer used, so every change of
a public name shows up in the history.

Deterministic ASCII output with CRLF.

Usage:
  python tools/schema/gen-gaeb-model.py                 write the units
  python tools/schema/gen-gaeb-model.py --check         exit 1 if a unit differs or the
                                                        stable units break the frozen API
                                                        (tools/check-api.py)
  python tools/schema/gen-gaeb-model.py --update-names  update names.json, then write
"""

import io
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
MERGED = os.path.join(HERE, "out", "gaeb-merged.json")
NAMES = os.path.join(HERE, "names.json")
MODEL_UNIT = os.path.join(ROOT, "source", "LandrixGaebXmlModel.pas")
CODES_UNIT = os.path.join(ROOT, "source", "LandrixGaebXmlCodes.pas")

CLASS_PREFIX = "TLandrixGaebXml"

# simple types mapped to hand-written types of LandrixGaebTypes
MAPPED_ENUMS = {"tgDP": "TLandrixGaebPhase", "tgVersion": "TLandrixGaebVersion",
                "tgGAEBVersDate": "TLandrixGaebEdition"}

RESERVED = set("""
and array as asm begin case class const constructor destructor dispinterface div do downto
else end except exports file finalization finally for function goto if implementation in
inherited initialization inline interface is label library mod nil not object of or out
packed procedure program property raise record repeat resourcestring set shl shr string then
threadvar to try type unit until uses var while with xor absolute abstract assembler automated
cdecl default dispid dynamic export external far forward index message near nodefault
overload override pascal private protected public published read readonly register
reintroduce resident safecall stdcall stored virtual write writeonly operator self result
specialize generic helper strict sealed final static reference implements experimental
deprecated platform on at
create free destroy classname classtype classinfo classparent instancesize inheritsfrom
methodaddress methodname fieldaddress afterconstruction beforedestruction dispatch
defaulthandler newinstance freeinstance cleanupinstance equals gethashcode tostring
length copy pos low high ord chr inc dec exit assigned trunc round abs include exclude
sizeof str val delete insert concat succ pred odd new dispose break continue halt
elementname present isempty ispresent clear children items count add
freeandnil hasvalue addvalue addnode getchildren fchildren haschildren
""".split())

# root types of the contexts and the suffix of their entry points
# (LandrixGaebXmlRead<suffix>Buffer, LandrixGaebXmlWrite<suffix>Utf8, ...)
ROOT_SUFFIX = {"tgGAEB": "", "tgGAEBQD": "QD"}
# the query of LandrixGaebTypes that says whether a target of the root is
# read or written
ROOT_SUPPORTED = {"tgGAEB": "LandrixGaebTargetIsSupported", "tgGAEBQD": "LandrixGaebTargetIsSupportedQD"}

# simple elements that hold Base64 data and are kept as UTF-8 bytes, never
# as UTF-16 text: (class schema name, element name)
BYTES_ELEMENTS = {("tgBoQQD/CtlgAttachment/Attachment", "Data")}

# attribute names that get the suffix Attr in every class (decision 21.10.2026)
ATTR_SUFFIX_ALWAYS = {"class", "style", "type"}


def fail(msg):
    sys.stderr.write("gen-gaeb-model: " + msg + "\n")
    sys.exit(2)


def cap(name):
    return name[:1].upper() + name[1:]


def default_class_name(schema_name):
    """tgItem -> Item; tgCOInfo/COInit -> COInfoCOInit; tgAward/group set by caller."""
    parts = schema_name.split("/")
    base = parts[0][2:] if parts[0].startswith("tg") else parts[0]
    return cap(base) + "".join(cap(p.lstrip("@")) for p in parts[1:])


def default_member_name(kind, name, clash_names):
    """kind: e (element field), a (attribute), c (child helper)."""
    n = cap(name)
    if kind == "a":
        if name.lower() in ATTR_SUFFIX_ALWAYS or name.lower() in RESERVED or name.lower() in clash_names:
            return n + "Attr"
        return n
    if kind == "c":
        return n  # used as Add<Name> only
    if name.lower() in RESERVED:
        return n + "Element"
    return n


def sanitize_code(value):
    s = re.sub(r"[^A-Za-z0-9]+", "_", value).strip("_")
    return s or "Empty"


def enum_prefix(type_suffix, taken):
    """gx + capitals of the type name (YesNo -> gxyn); longer when taken."""
    caps = "".join(ch for ch in type_suffix if ch.isupper() or ch.isdigit()).lower()
    candidates = ["gx" + caps] if caps else []
    plain = re.sub(r"[^A-Za-z0-9]", "", type_suffix).lower()
    candidates += ["gx" + plain[:k] for k in range(3, len(plain) + 1)]
    for c in candidates:
        if c not in taken:
            return c
    fail("no enum prefix for %s" % type_suffix)


class Names(object):
    """The committed name table; records what is used, reports what is missing."""

    def __init__(self, data, update):
        self.data = data
        self.update = update
        self.used = {"classes": set(), "members": set(), "enums": set()}
        self.missing = []

    def cls(self, schema_name, default):
        self.used["classes"].add(schema_name)
        table = self.data.setdefault("classes", {})
        if schema_name not in table:
            if not self.update:
                self.missing.append("class " + schema_name)
            table[schema_name] = default
        return table[schema_name]

    def member(self, key, default):
        self.used["members"].add(key)
        table = self.data.setdefault("members", {})
        if key not in table:
            if not self.update:
                self.missing.append("member " + key)
            table[key] = default
        return table[key]

    def enum(self, schema_name, default_type, default_prefix, values):
        self.used["enums"].add(schema_name)
        table = self.data.setdefault("enums", {})
        entry = table.get(schema_name)
        if entry is None and default_prefix is None:
            taken = set(e["prefix"] for e in table.values())
            default_prefix = enum_prefix(default_type[len(CLASS_PREFIX):], taken)
        if entry is None:
            if not self.update:
                self.missing.append("enum " + schema_name)
            entry = {"type": default_type, "prefix": default_prefix, "values": {}}
            table[schema_name] = entry
        for v in values:
            if v not in entry["values"]:
                if not self.update:
                    self.missing.append("enum value %s %r" % (schema_name, v))
                entry["values"][v] = sanitize_code(v)
        stale = [v for v in entry["values"] if v not in values]
        for v in stale:
            if self.update:
                del entry["values"][v]
            else:
                self.missing.append("unused enum value %s %r" % (schema_name, v))
        return entry

    def prune(self):
        for section in ("classes", "members", "enums"):
            table = self.data.get(section, {})
            for k in list(table):
                if k not in self.used[section]:
                    if self.update:
                        del table[k]
                    else:
                        self.missing.append("unused %s entry %s" % (section, k))


class Model(object):
    def __init__(self, merged, names):
        self.classes = merged["classes"]
        self.contexts = merged["contexts"]
        self.roots = list(merged["roots"])
        for r in self.roots:
            if r not in ROOT_SUFFIX:
                fail("root type %s has no entry in ROOT_SUFFIX" % r)
        self.names = names
        self.emit = {}       # schema type -> class info for emitted classes
        self.enums = []      # enum infos
        self.idents = {}     # lower-case identifier -> origin (global uniqueness)

    def ident(self, name, origin):
        key = name.lower()
        if key in self.idents and self.idents[key] != origin:
            fail("identifier %s used for %s and %s" % (name, self.idents[key], origin))
        self.idents[key] = origin
        return name

    def simple(self, tname):
        return tname.startswith("xs:") or self.classes[tname]["kind"] == "simple"

    def family(self, tname):
        if tname.startswith("xs:"):
            return {"xs:decimal": "decimaltext"}.get(tname, "text")
        return self.classes[tname]["family"]

    def value_type(self, tname, where):
        fam = self.family(tname)
        if fam == "decimal":
            return "TLandrixGaebDecimal"
        if fam == "decimaltext":
            return "TLandrixGaebDecimalText"
        if fam in ("text", "integer", "date", "time", "gYearMonth", "float", "boolean"):
            return "TLandrixGaebString"
        fail("%s: unsupported value family %s" % (where, fam))

    def root_of(self, ctx):
        """Root type of a context (from its description of extract-gaeb-xsd.py)."""
        if "root" not in ctx:
            path = os.path.join(HERE, "out", ctx["id"] + ".json")
            ctx["root"] = json.load(io.open(path, encoding="utf-8"))["root"]["type"]
        return ctx["root"]

    def root_contexts(self, root):
        return [c for c in self.contexts if c["publish"] and self.root_of(c) == root]

    def reachable(self):
        """Types reachable from the roots through published members: a type
        that only a widen decision replaced everywhere gets no class."""
        seen = set()
        todo = list(self.roots)
        while todo:
            n = todo.pop()
            if n in seen or n.startswith("xs:"):
                continue
            seen.add(n)
            c = self.classes[n]
            for f in c.get("fields", []):
                if f["name"] == "#children":
                    continue
                if f.get("published"):
                    todo.append(f["type"])
            for ch in c.get("children", []):
                if ch["published"]:
                    todo.append(ch["type"])
        return seen

    def build(self):
        reachable = self.reachable()
        complex_types = [n for n, c in sorted(self.classes.items())
                         if c["kind"] in ("complex", "simplecontent", "group") and c["published"]
                         and n in reachable]
        # class names
        for n in complex_types:
            c = self.classes[n]
            if c["kind"] == "group":
                continue
            suffix = self.names.cls(n, default_class_name(n))
            self.emit[n] = {"schema": n, "name": CLASS_PREFIX + suffix, "kind": c["kind"]}
        for n in complex_types:
            c = self.classes[n]
            if c["kind"] != "group":
                continue
            owner = c["owner"]
            first = [f for f in c["fields"] if not f["name"].startswith("#") and f["published"]]
            first_child = [ch for ch in c.get("children", []) if ch["published"]]
            hint = (first[0]["name"] if first and c["fields"][0]["name"] == first[0]["name"]
                    else first_child[0]["name"] if first_child else first[0]["name"])
            field = self.names.member(owner + "|#group", hint + "Group")
            suffix = self.names.cls(n, default_class_name(owner) + field)
            self.emit[n] = {"schema": n, "name": CLASS_PREFIX + suffix, "kind": "group",
                            "group_field": field}
        for info in self.emit.values():
            self.ident(info["name"], "class " + info["schema"])
        for n in sorted(self.emit):
            self.build_members(self.emit[n])
        for info in self.emit.values():
            for m in info["members"]:
                if m["kind"] == "list":
                    self.ident(m["cls"] + "List", "list of " + m["type"])
        self.build_enums()

    def build_members(self, info):
        n = info["schema"]
        c = self.classes[n]
        elements = set(f["name"].lower() for f in c.get("fields", []) if not f["name"].startswith("#"))
        attrs = []
        for a in c.get("attributes", []):
            if not a["published"]:
                continue
            pname = self.names.member(n + "|a:" + a["name"], default_member_name("a", a["name"], elements))
            attrs.append({"schema": a["name"], "name": pname, "type": a["type"],
                          "vtype": self.value_type(a["type"], n + "/@" + a["name"]),
                          "use": a["use"]})
        members = []
        for f in c.get("fields", []):
            if f["name"] == "#children":
                kids = []
                for ch in c.get("children", []):
                    if not ch["published"]:
                        continue
                    pname = self.names.member(n + "|c:" + ch["name"], default_member_name("c", ch["name"], set()))
                    if self.simple(ch["type"]):
                        if self.value_type(ch["type"], n + "/" + ch["name"]) != "TLandrixGaebString":
                            fail("%s: child %s with a non-text value" % (n, ch["name"]))
                        kids.append({"schema": ch["name"], "name": pname, "simple": True, "type": ch["type"]})
                    else:
                        kids.append({"schema": ch["name"], "name": pname, "simple": False,
                                     "type": ch["type"], "cls": self.emit[ch["type"]]["name"]})
                members.append({"kind": "children", "children": kids})
                continue
            if not f.get("published"):
                continue
            if f["name"] == "#group":
                g = self.emit[f["type"]]
                members.append({"kind": "list", "schema": "#group", "name": g["group_field"],
                                "cls": g["name"], "type": f["type"]})
                continue
            pname = self.names.member(n + "|e:" + f["name"], default_member_name("e", f["name"], set()))
            if self.simple(f["type"]):
                if f["list"]:
                    fail("%s: repeated simple element %s outside an ordered region" % (n, f["name"]))
                vtype = self.value_type(f["type"], n + "/" + f["name"])
                if (n, f["name"]) in BYTES_ELEMENTS:
                    if vtype != "TLandrixGaebString":
                        fail("%s: bytes element %s is not text" % (n, f["name"]))
                    vtype = "TLandrixXmlUtf8"
                members.append({"kind": "value", "schema": f["name"], "name": pname, "type": f["type"],
                                "vtype": vtype})
            else:
                kind = "list" if f["list"] else "object"
                members.append({"kind": kind, "schema": f["name"], "name": pname, "type": f["type"],
                                "cls": self.emit[f["type"]]["name"]})
        if c["kind"] == "simplecontent":
            if n == "tgImage":
                members.insert(0, {"kind": "base64", "schema": "", "name": "Base64", "type": "tgString"})
            else:
                st = sorted(c["simple"])[0]
                members.insert(0, {"kind": "value", "schema": "", "name": "Value", "type": st,
                                   "vtype": self.value_type(st, n + " content")})
        local = dict((x, True) for x in ("present", "elementname", "isempty", "ispresent", "clear",
                                          "destroy", "create", "free", "fchildren", "getchildren"))
        for m in members + attrs:
            if m.get("kind") != "children" and m["name"].lower() in RESERVED and m["name"] not in ("Value", "Base64"):
                fail("%s: member name %s is reserved" % (n, m["name"]))
            if m.get("kind") in ("object", "list"):
                for x in ("F" + m["name"], "Get" + m["name"]):
                    if x.lower() in local:
                        fail("%s: member name %s twice" % (n, x))
                    local[x.lower()] = True
            kind = m.get("kind", "attribute")
            names = [m["name"]] if kind != "children" else ["Children"] + ["Add" + k["name"] for k in m["children"]]
            if kind in ("object", "list"):
                names.append("Has" + m["name"])
            if kind == "children":
                names.append("HasChildren")
            for x in names:
                if x.lower() in local:
                    fail("%s: member name %s twice" % (n, x))
                local[x.lower()] = True
        info["members"] = members
        info["attributes"] = attrs

    def build_enums(self):
        referenced = set()
        for info in self.emit.values():
            for m in info["members"]:
                if m["kind"] == "value":
                    referenced.add(m["type"])
                if m["kind"] == "children":
                    referenced.update(k["type"] for k in m["children"] if k["simple"])
            referenced.update(a["type"] for a in info["attributes"])
        for n in sorted(referenced):
            if n.startswith("xs:") or n in MAPPED_ENUMS:
                continue
            c = self.classes[n]
            values = [e["value"] for e in c.get("enumeration", []) if e["published"]]
            if not values:
                continue
            suffix = default_class_name(n)
            entry = self.names.enum(n, CLASS_PREFIX + suffix, None, values)
            members = [entry["prefix"] + "None", entry["prefix"] + "Unrecognized"]
            members += [entry["prefix"] + entry["values"][v] for v in values]
            seen = set()
            for m in members:
                if m.lower() in seen:
                    fail("enum %s: member %s twice" % (n, m))
                seen.add(m.lower())
                self.ident(m, "enum member of " + n)
            self.ident(entry["type"], "enum " + n)
            self.enums.append({"schema": n, "type": entry["type"], "members": members,
                               "values": values, "open": c.get("open", False)})


# ---- Pascal output ----

HEADER = """{
  GAEB-for-Pascal

  Copyright (C) 2026 Landrix Software GmbH & Co. KG

  This file is dual-licensed under:
  - GNU GPL version 3 or later; or
  - the Landrix Software Commercial License.

  See LICENSE and commercial.license.md.

  SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Landrix-Commercial
}

{ GENERATED by tools/schema/gen-gaeb-model.py from the GAEB DA XML schemas
  3.2, 3.3 and 3.4 (tools/schema/manifest.json) - do not edit; change the
  generator and run it again.
  DE: ERZEUGT von tools/schema/gen-gaeb-model.py aus den GAEB-DA-XML-Schemas
  3.2, 3.3 und 3.4 (tools/schema/manifest.json) - nicht von Hand aendern; den
  Generator aendern und erneut ausfuehren. }
"""


def wrap_comment(lines_en, lines_de, indent):
    """{ English. DE: German. } wrapped at 100 columns."""
    out = []
    words = ("{ " + lines_en + " DE: " + lines_de + " }").split(" ")
    line = indent
    for w in words:
        if len(line) + len(w) + 1 > 100 and line.strip():
            out.append(line.rstrip())
            line = indent + "  "
        line += w + " "
    out.append(line.rstrip())
    return out


def value_clear(m):
    if m["vtype"] in ("TLandrixGaebString", "TLandrixXmlUtf8"):
        return "%s := '';" % m["name"]
    return "%s.Clear;" % m["name"]


def value_empty(m):
    if m["vtype"] in ("TLandrixGaebString", "TLandrixXmlUtf8"):
        return "(%s = '')" % m["name"]
    return "not %s.HasValue" % m["name"]


def type_label(tname):
    return tname


def gen_model(model):
    out = []
    w = out.append
    w(HEADER)
    w("""{ GAEB DA XML syntax model: the document as object tree, one class per
  schema type with element content. Values are
  lexical text ('' = absent) except bounded decimals (TLandrixGaebDecimal)
  and unbounded decimals (TLandrixGaebDecimalText). Single complex children
  are created on first access and never nil; HasX tells whether a child is
  present without creating it. Repeated choices keep their elements in
  Children in document order. Presence: see LandrixGaebXmlBase. The model
  unites GAEB DA XML 3.2, 3.3 and 3.4; an element that a target does not
  have is reported when writing that target.

  DE: GAEB-DA-XML-Syntaxmodell: das Dokument als Objektbaum, eine Klasse je
  Schematyp mit Elementinhalt. Werte sind
  lexikalischer Text ('' = nicht vorhanden), ausser begrenzten Dezimalen
  (TLandrixGaebDecimal) und unbegrenzten Dezimalen
  (TLandrixGaebDecimalText). Einzelne komplexe Kinder werden beim ersten
  Zugriff angelegt und sind nie nil; HasX sagt, ob ein Kind vorhanden ist,
  ohne es anzulegen. Wiederholte Choices halten ihre Elemente in Children
  in Dokumentreihenfolge. Vorhandensein: siehe LandrixGaebXmlBase. Das Modell
  vereint GAEB DA XML 3.2, 3.3 und 3.4; ein Element, das ein Ziel nicht
  kennt, wird beim Schreiben dieses Ziels gemeldet. }

{ API: stable. Covered by semantic versioning from release 1.0 on.
  DE: API: stabil. Ab Version 1.0 durch die semantische Versionierung
  abgedeckt. }

unit LandrixGaebXmlModel;

{$I LandrixGaeb.inc}

interface

uses
  SysUtils,
  Classes,
  Contnrs,
  LandrixXmlBase,
  LandrixGaebTypes,
  LandrixGaebXmlBase;

type""")
    infos = [model.emit[n] for n in sorted(model.emit, key=lambda k: model.emit[k]["name"].lower())]
    for info in infos:
        w("  %s = class;" % info["name"])
    w("")
    listed = sorted(set(m["cls"] for info in infos for m in info["members"] if m["kind"] == "list"),
                    key=str.lower)
    for cls in listed:
        w("\n".join(wrap_comment("List of %s (owns its items)." % cls,
                                 "Liste von %s (besitzt ihre Eintraege)." % cls, "  ")))
        w("  %sList = class(TObjectList)" % cls)
        w("  protected")
        w("    function GetItem(Index: TLandrixGaebListIndex): %s;" % cls)
        w("  public")
        w("    { Appends a new item and returns it. DE: Haengt einen neuen Eintrag an")
        w("      und liefert ihn. }")
        w("    function Add: %s;" % cls)
        w("    { True if no item is present. DE: True, wenn kein Eintrag vorhanden ist. }")
        w("    function IsEmpty: Boolean;")
        w("    { The items. DE: Die Eintraege. }")
        w("    property Items[Index: TLandrixGaebListIndex]: %s read GetItem; default;" % cls)
        w("  end;")
        w("")
    for info in infos:
        gen_class_decl(info, w)
    w("implementation")
    w("")
    for cls in listed:
        w("{ %sList }" % cls)
        w("")
        w("function %sList.GetItem(Index: TLandrixGaebListIndex): %s;" % (cls, cls))
        w("begin")
        w("  Result := %s(inherited Items[Index]);" % cls)
        w("end;")
        w("")
        w("function %sList.Add: %s;" % (cls, cls))
        w("begin")
        w("  Result := %s.Create;" % cls)
        w("  inherited Add(Result);")
        w("end;")
        w("")
        w("function %sList.IsEmpty: Boolean;" % cls)
        w("var")
        w("  I: TLandrixGaebListIndex;")
        w("begin")
        w("  Result := False;")
        w("  for I := 0 to Count - 1 do")
        w("    if Items[I].IsPresent then")
        w("      Exit;")
        w("  Result := True;")
        w("end;")
        w("")
    for info in infos:
        gen_class_impl(info, w)
    w("end.")
    return "\r\n".join("\n".join(out).split("\n")) + "\r\n"


def describe(info):
    s = info["schema"]
    if info["kind"] == "group":
        return ("Repeated group of %s (a mandatory member and the elements that belong to it)." % s.split("/")[0],
                "Wiederholte Gruppe von %s (ein Pflichtglied und die zugehoerigen Elemente)." % s.split("/")[0])
    if info["kind"] == "simplecontent":
        return ("Schema type %s: text content with attributes." % s,
                "Schematyp %s: Textinhalt mit Attributen." % s)
    return ("Schema type %s." % s, "Schematyp %s." % s)


def gen_class_decl(info, w):
    en, de = describe(info)
    w("\n".join(wrap_comment(en, de, "  ")))
    w("  %s = class(TLandrixGaebXmlNode)" % info["name"])
    objs = [m for m in info["members"] if m["kind"] in ("object", "list")]
    kids = [m for m in info["members"] if m["kind"] == "children"]
    if objs or kids:
        w("  private")
        for m in objs:
            t = m["cls"] + ("List" if m["kind"] == "list" else "")
            w("    F%s: %s;" % (m["name"], t))
        if kids:
            w("    FChildren: TLandrixGaebXmlNodeList;")
        for m in objs:
            t = m["cls"] + ("List" if m["kind"] == "list" else "")
            w("    function Get%s: %s;" % (m["name"], t))
        if kids:
            w("    function GetChildren: TLandrixGaebXmlNodeList;")
    w("  public")
    for m in info["members"]:
        if m["kind"] == "value":
            if m["schema"] and m["vtype"] == "TLandrixXmlUtf8":
                en = "Element %s (%s): Base64 data as UTF-8 bytes, never UTF-16." % (m["schema"], m["type"])
                de = "Element %s (%s): Base64-Daten als UTF-8-Bytes, nie UTF-16." % (m["schema"], m["type"])
            elif m["schema"]:
                en = "Element %s (%s)." % (m["schema"], m["type"])
                de = "Element %s (%s)." % (m["schema"], m["type"])
            else:
                en = "Text content (%s)." % m["type"]
                de = "Textinhalt (%s)." % m["type"]
            w("\n".join(wrap_comment(en, de, "    ")))
            w("    %s: %s;" % (m["name"], m["vtype"]))
        elif m["kind"] == "base64":
            w("\n".join(wrap_comment("Image data as Base64 text (UTF-8 bytes, never UTF-16).",
                                     "Bilddaten als Base64-Text (UTF-8-Bytes, nie UTF-16).", "    ")))
            w("    Base64: TLandrixXmlUtf8;")
    for a in info["attributes"]:
        req = ", required" if a["use"] == "required" else ""
        req_de = ", Pflicht" if a["use"] == "required" else ""
        w("\n".join(wrap_comment("Attribute %s (%s%s)." % (a["schema"], a["type"], req),
                                 "Attribut %s (%s%s)." % (a["schema"], a["type"], req_de), "    ")))
        w("    %s: %s;" % (a["name"], a["vtype"]))
    w("    destructor Destroy; override;")
    w("    function IsEmpty: Boolean; override;")
    w("    procedure Clear; override;")
    for m in objs:
        t = m["cls"] + ("List" if m["kind"] == "list" else "")
        if m["schema"] == "#group":
            en = "Repeated groups (%s)." % m["cls"]
            de = "Wiederholte Gruppen (%s)." % m["cls"]
        elif m["kind"] == "list":
            en = "Element %s (%s), repeated; created on first access." % (m["schema"], m["type"])
            de = "Element %s (%s), wiederholt; beim ersten Zugriff angelegt." % (m["schema"], m["type"])
        else:
            en = "Element %s (%s); created on first access, never nil." % (m["schema"], m["type"])
            de = "Element %s (%s); beim ersten Zugriff angelegt, nie nil." % (m["schema"], m["type"])
        w("\n".join(wrap_comment(en, de, "    ")))
        w("    property %s: %s read Get%s;" % (m["name"], t, m["name"]))
        w("\n".join(wrap_comment("True if %s is present; creates nothing." % m["name"],
                                 "True, wenn %s vorhanden ist; legt nichts an." % m["name"], "    ")))
        w("    function Has%s: Boolean;" % m["name"])
    for k in kids:
        names = ", ".join(c["schema"] for c in k["children"])
        w("\n".join(wrap_comment("Ordered child elements (%s) in document order; created on first access." % names,
                                 "Geordnete Kindelemente (%s) in Dokumentreihenfolge; beim ersten Zugriff angelegt." % names,
                                 "    ")))
        w("    property Children: TLandrixGaebXmlNodeList read GetChildren;")
        w("    { True if a child is present; creates nothing. DE: True, wenn ein Kind")
        w("      vorhanden ist; legt nichts an. }")
        w("    function HasChildren: Boolean;")
        for c in k["children"]:
            if c["simple"]:
                w("\n".join(wrap_comment("Appends element %s (%s) to Children." % (c["schema"], c["type"]),
                                         "Haengt Element %s (%s) an Children an." % (c["schema"], c["type"]), "    ")))
                w("    function Add%s(const AValue: TLandrixGaebString): TLandrixGaebXmlValueNode;" % c["name"])
            else:
                w("\n".join(wrap_comment("Appends element %s (%s) to Children." % (c["schema"], c["type"]),
                                         "Haengt Element %s (%s) an Children an." % (c["schema"], c["type"]), "    ")))
                w("    function Add%s: %s;" % (c["name"], c["cls"]))
    w("  end;")
    w("")


def gen_class_impl(info, w):
    name = info["name"]
    objs = [m for m in info["members"] if m["kind"] in ("object", "list")]
    kids = [m for m in info["members"] if m["kind"] == "children"]
    values = [m for m in info["members"] if m["kind"] == "value"] + info["attributes"]
    b64 = [m for m in info["members"] if m["kind"] == "base64"]
    w("{ %s }" % name)
    w("")
    for m in objs:
        t = m["cls"] + ("List" if m["kind"] == "list" else "")
        w("function %s.Get%s: %s;" % (name, m["name"], t))
        w("begin")
        w("  if F%s = nil then" % m["name"])
        if m["kind"] == "object":
            w("  begin")
            w("    F%s := %s.Create;" % (m["name"], t))
            w("    F%s.ElementName := '%s';" % (m["name"], m["schema"]))
            w("  end;")
        else:
            w("    F%s := %s.Create;" % (m["name"], t))
        w("  Result := F%s;" % m["name"])
        w("end;")
        w("")
        w("function %s.Has%s: Boolean;" % (name, m["name"]))
        w("begin")
        if m["kind"] == "object":
            w("  Result := (F%s <> nil) and F%s.IsPresent;" % (m["name"], m["name"]))
        else:
            w("  Result := (F%s <> nil) and not F%s.IsEmpty;" % (m["name"], m["name"]))
        w("end;")
        w("")
    for k in kids:
        w("function %s.GetChildren: TLandrixGaebXmlNodeList;" % name)
        w("begin")
        w("  if FChildren = nil then")
        w("    FChildren := TLandrixGaebXmlNodeList.Create;")
        w("  Result := FChildren;")
        w("end;")
        w("")
        w("function %s.HasChildren: Boolean;" % name)
        w("begin")
        w("  Result := (FChildren <> nil) and not FChildren.IsEmpty;")
        w("end;")
        w("")
        for c in k["children"]:
            if c["simple"]:
                w("function %s.Add%s(const AValue: TLandrixGaebString): TLandrixGaebXmlValueNode;" % (name, c["name"]))
                w("begin")
                w("  Result := GetChildren.AddValue('%s', AValue);" % c["schema"])
                w("end;")
            else:
                w("function %s.Add%s: %s;" % (name, c["name"], c["cls"]))
                w("begin")
                w("  Result := %s.Create;" % c["cls"])
                w("  Result.ElementName := '%s';" % c["schema"])
                w("  GetChildren.AddNode(Result);")
                w("end;")
            w("")
    w("destructor %s.Destroy;" % name)
    w("begin")
    for m in objs:
        w("  F%s.Free;" % m["name"])
    if kids:
        w("  FChildren.Free;")
    w("  inherited Destroy;")
    w("end;")
    w("")
    w("function %s.IsEmpty: Boolean;" % name)
    w("begin")
    conds = ["inherited IsEmpty"] + [value_empty(m) for m in values]
    conds += ["(Base64 = '')" for _ in b64]
    conds += ["not Has%s" % m["name"] for m in objs]
    conds += ["not HasChildren" for _ in kids]
    line = "  Result := " + conds[0]
    for cnd in conds[1:]:
        w(line + " and")
        line = "    " + cnd
    w(line + ";")
    w("end;")
    w("")
    w("procedure %s.Clear;" % name)
    w("begin")
    w("  inherited Clear;")
    for m in values:
        w("  " + value_clear(m))
    for _ in b64:
        w("  Base64 := '';")
    for m in objs:
        w("  FreeAndNil(F%s);" % m["name"])
    if kids:
        w("  FreeAndNil(FChildren);")
    w("end;")
    w("")


def gen_codes(model):
    out = []
    w = out.append
    w(HEADER)
    w("""{ Codes of the enumerated GAEB DA XML simple types as Pascal enumerations,
  with conversion from and to the code text of the syntax model. The first
  member of every enumeration means "no value" (''), the second a code the
  schema does not list (kept as text in the model). Member names are
  stable; ordinal values are not part of the API. The exchange phase (DP),
  the version and the schema edition use TLandrixGaebPhase,
  TLandrixGaebVersion and TLandrixGaebEdition of LandrixGaebTypes.

  DE: Codes der aufgezaehlten einfachen GAEB-DA-XML-Typen als
  Pascal-Aufzaehlungen mit Umwandlung von und zum Codetext des
  Syntaxmodells. Das erste Element jeder Aufzaehlung bedeutet "kein Wert"
  (''), das zweite einen Code, den das Schema nicht kennt (im Modell als
  Text erhalten). Die Elementnamen sind stabil, die Ordinalwerte gehoeren
  nicht zur API. Austauschphase (DP), Version und Schema-Ausgabe benutzen
  TLandrixGaebPhase, TLandrixGaebVersion und TLandrixGaebEdition aus
  LandrixGaebTypes. }

{ API: internal. May change in any release, also after 1.0; use the
  stable units instead (see README).
  DE: API: intern. Kann sich in jeder Version aendern, auch nach 1.0;
  stattdessen die stabilen Units verwenden (siehe README). }

unit LandrixGaebXmlCodes;

{$I LandrixGaeb.inc}

interface

uses
  LandrixXmlBase,
  LandrixGaebTypes;

type""")
    for e in model.enums:
        note = " The schema also allows other values (open list)." if e["open"] else ""
        note_de = " Das Schema erlaubt auch andere Werte (offene Liste)." if e["open"] else ""
        w("\n".join(wrap_comment("Codes of %s.%s" % (e["schema"], note),
                                 "Codes von %s.%s" % (e["schema"], note_de), "  ")))
        line = "  %s = (" % e["type"]
        parts = []
        for i, m in enumerate(e["members"]):
            parts.append(m + ("," if i < len(e["members"]) - 1 else ");"))
        cur = line
        for p in parts:
            if len(cur) + len(p) + 1 > 100:
                w(cur.rstrip())
                cur = "    "
            cur += p + " "
        w(cur.rstrip())
        w("")
    for e in model.enums:
        t = e["type"]
        short = t[len(CLASS_PREFIX):]
        w("\n".join(wrap_comment("Enumeration value of a %s code ('' -> first member, unknown code -> second)." % e["schema"],
                                 "Aufzaehlungswert eines %s-Codes ('' -> erstes Element, unbekannter Code -> zweites)." % e["schema"],
                                 "")))
        w("function LandrixGaebXml%sFromText(const AText: TLandrixGaebString): %s;" % (short, t))
        w("\n".join(wrap_comment("Code text of a %s value ('' for the first two members)." % e["schema"],
                                 "Codetext eines %s-Werts ('' fuer die ersten beiden Elemente)." % e["schema"], "")))
        w("function LandrixGaebXml%sToText(AValue: %s): TLandrixGaebString;" % (short, t))
        w("")
    w("implementation")
    w("")
    w("""{ Index of AText in ACodes (the first two entries are skipped), 0 for '',
  1 for an unknown code. }
function CodeIndex(const AText: TLandrixGaebString; const ACodes: array of TLandrixXmlUtf8): Integer;
var
  U: TLandrixXmlUtf8;
  I: Integer;
begin
  Result := 0;
  if AText = '' then
    Exit;
  U := LandrixXmlWideToUtf8(AText);
  for I := 2 to Integer(High(ACodes)) do
    if ACodes[I] = U then
    begin
      Result := I;
      Exit;
    end;
  Result := 1;
end;
""")
    w("const")
    for e in model.enums:
        t = e["type"]
        short = t[len(CLASS_PREFIX):]
        codes = ["''", "''"] + ["'%s'" % v.replace("'", "''") for v in e["values"]]
        line = "  %sCodes: array[%s] of TLandrixXmlUtf8 = (" % (short, t)
        cur = line
        for i, cde in enumerate(codes):
            part = cde + ("," if i < len(codes) - 1 else ");")
            if len(cur) + len(part) + 1 > 100:
                w(cur.rstrip())
                cur = "    "
            cur += part + " "
        w(cur.rstrip())
    w("")
    for e in model.enums:
        t = e["type"]
        short = t[len(CLASS_PREFIX):]
        w("function LandrixGaebXml%sFromText(const AText: TLandrixGaebString): %s;" % (short, t))
        w("begin")
        w("  Result := %s(CodeIndex(AText, %sCodes));" % (t, short))
        w("end;")
        w("")
        w("function LandrixGaebXml%sToText(AValue: %s): TLandrixGaebString;" % (short, t))
        w("begin")
        w("  Result := LandrixXmlUtf8ToWide(%sCodes[AValue]);" % short)
        w("end;")
        w("")
    w("end.")
    return "\r\n".join("\n".join(out).split("\n")) + "\r\n"


# ---- reader ----

READER_UNIT = os.path.join(ROOT, "source", "LandrixGaebXmlReader.pas")


def proc_name(info):
    return "Read" + info["name"][len(CLASS_PREFIX):]


def dispatch_entries(model, info):
    """(index, member, group) for every element the class reads directly;
    members of a group come with the group's index and the group info."""
    entries = []
    index = 0
    for m in info["members"]:
        if m["kind"] in ("base64",) or (m["kind"] == "value" and not m["schema"]):
            continue
        if m["kind"] == "children":
            for k in m["children"]:
                entries.append((index, {"kind": "child", "child": k}, None))
        elif m["kind"] == "list" and m["schema"] == "#group":
            g = model.emit[m["type"]]
            for gi, gm, _ in dispatch_entries(model, g):
                entries.append((index, gm, {"field": m["name"], "index": gi, "info": g}))
        else:
            entries.append((index, m, None))
        index += 1
    return entries


def element_of(m):
    return m["child"]["schema"] if m["kind"] == "child" else m["schema"]


def single(m):
    return m["kind"] in ("value", "object")


def have_expr(m, target):
    """Pascal expression: the single member m of target is already set."""
    if m["kind"] == "object":
        return "%s.Has%s" % (target, m["name"])
    if m["kind"] == "value":
        if m["vtype"] in ("TLandrixGaebString", "TLandrixXmlUtf8"):
            # an empty element was read as well: it is marked empty
            return "((%s.%s <> '') or %s.IsMarkedEmpty('%s'))" % (
                target, m["name"], target, m["schema"])
        # an empty or invalid decimal element was read as well: marked empty
        return "(%s.%s.HasValue or %s.IsMarkedEmpty('%s'))" % (
            target, m["name"], target, m["schema"])
    return "False"


def read_member(m, target, ind):
    """Statements reading member m into the object expression target."""
    if m["kind"] == "child":
        k = m["child"]
        if k["simple"]:
            return [ind + "%s.Add%s(C.ElementText).Present := True;" % (target, k["name"])]
        return [ind + "%s(C, %s.Add%s);" % ("Read" + k["cls"][len(CLASS_PREFIX):], target, k["name"])]
    if m["kind"] == "value":
        if m["vtype"] in ("TLandrixGaebDecimal", "TLandrixGaebDecimalText"):
            call = "ElementDecimal" if m["vtype"] == "TLandrixGaebDecimal" else "ElementDecimalText"
            return [ind + "C.%s(%s.%s);" % (call, target, m["name"]),
                    ind + "if not %s.%s.HasValue then" % (target, m["name"]),
                    ind + "  %s.MarkEmpty('%s');" % (target, m["schema"])]
        call = "ElementTextUtf8" if m["vtype"] == "TLandrixXmlUtf8" else "ElementText"
        return [ind + "%s.%s := C.%s;" % (target, m["name"], call),
                ind + "if %s.%s = '' then" % (target, m["name"]),
                ind + "  %s.MarkEmpty('%s');" % (target, m["schema"])]
    reader = "Read" + m["cls"][len(CLASS_PREFIX):]
    if m["kind"] == "object":
        return [ind + "%s(C, %s.%s);" % (reader, target, m["name"])]
    return [ind + "%s(C, %s.%s.Add);" % (reader, target, m["name"])]


# Lists of GAEB DA XML 3.0/3.1 that may contain lists directly: element name
# and type of the list read into a new list item.
NESTED_LISTS = {
    "tgul": [("ul", "tgul"), ("ol", "tgol")],
    "tgol": [("ul", "tgul"), ("ol", "tgol")],
    "tgulTC": [("ul", "tgulTC"), ("ol", "tgolTC")],
    "tgolTC": [("ul", "tgulTC"), ("ol", "tgolTC")],
}


# GAEB DA XML 3.0 has mixed content in p (tgpMLText mixed="true"): text in
# p is content there, read into a span of the model (3.2 onwards: element
# content only)
MIXED_LEGACY = {"tgpMLText"}


def gen_read_proc(model, info, w):
    schema_name = next(k for k, v in model.emit.items() if v is info)
    mixed = schema_name in MIXED_LEGACY
    entries = dispatch_entries(model, info)
    groups = {}
    for _, _, g in entries:
        if g is not None:
            groups[g["field"]] = g["info"]
    has_children = any(m["kind"] == "children" for m in info["members"])
    content = [m for m in info["members"] if m["kind"] == "base64" or (m["kind"] == "value" and not m["schema"])]
    w("procedure %s(C: TLandrixGaebXmlReadContext; O: %s);" % (proc_name(info), info["name"]))
    w("var")
    if content:
        w("  I: Integer;")
    elif entries:
        w("  I, D, Last: Integer;")
    else:
        w("  I, D: Integer;")
    for field, g in sorted(groups.items()):
        w("  G%s: %s;" % (field, g["name"]))
        w("  G%sLast: Integer;" % field)
    if mixed:
        w("  T: TLandrixGaebString;")
        w("  Span: TLandrixGaebXmlSpan;")
    w("begin")
    w("  C.Enter(O);")
    w("  for I := 0 to C.Reader.AttributeCount - 1 do")
    w("    if C.IsPlainAttribute(I) then")
    first = True
    for a in info["attributes"]:
        kw = "if" if first else "else if"
        first = False
        w("      %s C.AttributeIs(I, '%s') then" % (kw, a["schema"]))
        if a["vtype"] == "TLandrixGaebDecimal":
            w("        C.AttributeDecimal(I, O.%s)" % a["name"])
        elif a["vtype"] == "TLandrixGaebDecimalText":
            w("        C.AttributeDecimalText(I, O.%s)" % a["name"])
        else:
            w("      begin")
            w("        O.%s := C.AttributeText(I);" % a["name"])
            w("        if O.%s = '' then" % a["name"])
            w("          O.MarkEmpty('@%s');" % a["schema"])
            w("      end")
    w("      %sC.UnknownAttribute(I);" % ("" if first else "else "))
    if content:
        m = content[0]
        if m["kind"] == "base64":
            w("  O.Base64 := C.ContentTextUtf8;")
        elif m["vtype"] == "TLandrixGaebDecimal":
            w("  C.ContentDecimal(O.Value);")
        elif m["vtype"] == "TLandrixGaebDecimalText":
            w("  C.ContentDecimalText(O.Value);")
        else:
            w("  O.Value := C.ContentText;")
        w("end;")
        w("")
        return
    w("  D := C.Reader.Depth;")
    if entries:
        w("  Last := -1;")
    for field in sorted(groups):
        w("  G%s := nil;" % field)
        w("  G%sLast := -1;" % field)
    w("  while C.Next(D) do")
    w("    case C.Reader.TokenType of")
    w("      xttStartElement:")
    w("        if C.IsGaeb then")
    first = True
    for index, m, g in entries:
        kw = "if" if first else "else if"
        first = False
        w("          %s C.NameIs('%s') then" % (kw, element_of(m)))
        w("          begin")
        if g is None and single(m):
            w("            if C.Order(Last, %d, True, %s) then" % (index, have_expr(m, "O")))
        else:
            w("            if C.Order(Last, %d, False, False) then" % index)
        if g is None:
            w("            begin")
            for line in read_member(m, "O", "              "):
                w(line)
            w("            end;")
        else:
            f = g["field"]
            w("            begin")
            w("              if (G%s = nil) or C.NewGroup(G%sLast, %d, %s) then" % (f, f, g["index"],
                                                                                  "True" if single(m) else "False"))
            w("              begin")
            w("                G%s := O.%s.Add;" % (f, f))
            w("                G%s.Present := True;" % f)
            w("                G%sLast := -1;" % f)
            w("              end;")
            w("              if C.Order(G%sLast, %d, %s, False) then" % (f, g["index"], "True" if single(m) else "False"))
            w("              begin")
            for line in read_member(m, "G" + f, "                "):
                w(line)
            w("              end;")
            w("            end;")
        w("          end")
    # GAEB DA XML 3.0/3.1 allows a list directly inside a list: read it into
    # a new list item (li may hold lists); later versions do not allow it
    nested = NESTED_LISTS.get(schema_name)
    if nested and not first:
        li_index = next(i for i, m, g in entries if element_of(m) == "li")
        for name, typ in nested:
            w("          else if C.Legacy and C.NameIs('%s') then" % name)
            w("          begin")
            w("            if C.Order(Last, %d, False, False) then" % li_index)
            w("            begin")
            w("              C.NestedList;")
            w("              %s(C, O.Li.Add.Add%s);" % (proc_name(model.emit[typ]), name.capitalize()))
            w("            end;")
            w("          end")
    if first:
        w("          C.UnknownElement;")
    else:
        w("          else")
        w("            C.UnknownElement;")
    w("      xttText, xttCData:")
    if mixed:
        w("        if C.MixedParagraphs then")
        w("        begin")
        w("          if C.MixedText(T) then")
        w("          begin")
        w("            Span := O.AddSpan;")
        w("            Span.Present := True;")
        w("            Span.Value := T;")
        w("          end;")
        w("        end")
        w("        else if not C.TextIsBlank then")
    else:
        w("        if not C.TextIsBlank then")
    w("          C.TextInElementContent(%s);" % ("O.Children" if has_children else "nil"))
    w("    else")
    w("      ;")
    w("    end;")
    w("end;")
    w("")



READ_DECL = """{ Reads a GAEB DA XML document from a buffer that holds the whole input.
  Targets outside the schemas of the model raise ELandrixGaebError.
  ADiagnostics may be nil; ADetection returns format and target.
  DE: Liest ein GAEB-DA-XML-Dokument aus einem Puffer mit der ganzen
  Eingabe. Ziele ausserhalb der Schemas des Modells loesen
  ELandrixGaebError aus. ADiagnostics darf nil sein; ADetection liefert
  Format und Ziel. }
function LandrixGaebXmlRead@SFX@Buffer(Buffer: Pointer; Size: Integer;
  ADiagnostics: TLandrixGaebDiagnostics; out ADetection: TLandrixGaebDetection): @CLS@;

{ Reads from a stream (current position to the end). AMaxSize <= 0 means
  LandrixGaebDefaultMaxSize; larger input raises ELandrixGaebError before
  anything is read.
  DE: Liest aus einem Stream (aktuelle Position bis zum Ende).
  AMaxSize <= 0 bedeutet LandrixGaebDefaultMaxSize; groessere Eingaben
  loesen ELandrixGaebError aus, bevor etwas gelesen wird. }
function LandrixGaebXmlRead@SFX@Stream(AStream: TStream; ADiagnostics: TLandrixGaebDiagnostics;
  AMaxSize: Int64; out ADetection: TLandrixGaebDetection): @CLS@;

{ Reads a file. DE: Liest eine Datei. }
function LandrixGaebXmlRead@SFX@File(const AFileName: string; ADiagnostics: TLandrixGaebDiagnostics;
  AMaxSize: Int64; out ADetection: TLandrixGaebDetection): @CLS@;

"""

# comment in front of the entry points of a root other than tgGAEB
READ_DECL_NOTE = {
    "tgGAEBQD": """{ Quantity determination (X31, root type tgGAEBQD): the same three entry
  points for a document whose root holds QtyDeterm instead of Award. A
  document of another phase raises ELandrixGaebError here, an X31 document
  raises it in LandrixGaebXmlReadBuffer.
  DE: Mengenermittlung (X31, Wurzeltyp tgGAEBQD): dieselben drei Einstiege
  fuer ein Dokument, dessen Wurzel QtyDeterm statt Award enthaelt. Ein
  Dokument einer anderen Phase loest hier ELandrixGaebError aus, ein
  X31-Dokument in LandrixGaebXmlReadBuffer. }

""",
}

READ_REJECT = """function RejectMessage(ADiagnostics: TLandrixGaebDiagnostics; AFirst: Integer): string;
var
  I: TLandrixGaebListIndex;
begin
  Result := 'input is not a readable GAEB DA XML document';
  for I := AFirst to ADiagnostics.Count - 1 do
    if ADiagnostics[I].Severity >= gsError then
    begin
      Result := Result + ': [' + ADiagnostics[I].RuleId + '] ' + ADiagnostics[I].Message;
      Exit;
    end;
end;

function TargetText(const ATarget: TLandrixGaebTarget): string;
begin
  Result := 'GAEB DA XML ' + LandrixXmlUtf8ToString(LandrixGaebVersionToText(ATarget.Version)) + ' ' +
    LandrixXmlUtf8ToString(LandrixGaebEditionToText(ATarget.Edition)) + ' DA' +
    LandrixXmlUtf8ToString(LandrixGaebPhaseToDP(ATarget.Phase));
end;

"""

# what the documents of a root are called in messages
ROOT_KIND = {"tgGAEB": "a bill of quantities document", "tgGAEBQD": "a quantity determination"}

READ_ENTRY = """function LandrixGaebXmlRead@SFX@Buffer(Buffer: Pointer; Size: Integer;
  ADiagnostics: TLandrixGaebDiagnostics; out ADetection: TLandrixGaebDetection): @CLS@;
var
  Diags: TLandrixGaebDiagnostics;
  First: Integer;
  Reader: TLandrixXmlReader;
  Context: TLandrixGaebXmlReadContext;
begin
  Diags := ADiagnostics;
  if Diags = nil then
    Diags := TLandrixGaebDiagnostics.Create;
  try
    First := Integer(Diags.Count);
    ADetection := LandrixGaebDetectBuffer(Buffer, Size, False, Diags);
    if not ADetection.Accepted or (ADetection.Format <> gfXml) then
      raise ELandrixGaebError.Create(RejectMessage(Diags, First));
@OTHER@    if not @SUPPORTED@(ADetection.Target, False) or
      not @COVERS@(ADetection.Target) then
      raise ELandrixGaebError.Create(TargetText(ADetection.Target) + ' is not supported for reading');
  finally
    if ADiagnostics = nil then
      Diags.Free;
  end;
  Reader := TLandrixXmlReader.Create;
  try
    Reader.LoadFromBuffer(PAnsiChar(Buffer)^, Size);
    Context := TLandrixGaebXmlReadContext.Create(Reader, ADetection.Namespace, ADiagnostics);
    try
      Context.MixedParagraphs := ADetection.Target.Version = gv30;
      Result := @CLS@.Create;
      try
        if Context.MoveToRoot then
          @PROC@(Context, Result);
        while Reader.Read do
          ;
        Context.Finish;
      except
        Result.Free;
        raise;
      end;
    finally
      Context.Free;
    end;
  finally
    Reader.Free;
  end;
end;

function LandrixGaebXmlRead@SFX@Stream(AStream: TStream; ADiagnostics: TLandrixGaebDiagnostics;
  AMaxSize: Int64; out ADetection: TLandrixGaebDetection): @CLS@;
var
  Remaining: Int64;
  Buffer: AnsiString;
  Count: Integer;
begin
  if AMaxSize <= 0 then
    AMaxSize := LandrixGaebDefaultMaxSize;
  if AMaxSize > MaxInt then
    AMaxSize := MaxInt;
  Remaining := AStream.Size - AStream.Position;
  if Remaining > AMaxSize then
    raise ELandrixGaebError.Create('input of ' + IntToStr(Remaining) +
      ' bytes exceeds the size limit of ' + IntToStr(AMaxSize) + ' bytes');
  Count := Integer(Remaining);
  Buffer := '';
  SetLength(Buffer, Count);
  if Count > 0 then
    AStream.ReadBuffer(Buffer[1], Count);
  Result := LandrixGaebXmlRead@SFX@Buffer(Pointer(Buffer), Count, ADiagnostics, ADetection);
end;

function LandrixGaebXmlRead@SFX@File(const AFileName: string; ADiagnostics: TLandrixGaebDiagnostics;
  AMaxSize: Int64; out ADetection: TLandrixGaebDetection): @CLS@;
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
  try
    Result := LandrixGaebXmlRead@SFX@Stream(Stream, ADiagnostics, AMaxSize, ADetection);
  finally
    Stream.Free;
  end;
end;

"""


def target_cond(ctx):
    return "((ATarget.Version = gv%s) and (ATarget.Edition = ge%s) and (ATarget.Phase = gp%s))" % (
        ctx["version"].replace(".", ""), ctx["edition"].replace("-", "_"), ctx["phase"].replace(".", "_"))


def gen_read_decl(model):
    text = ""
    for root_type in model.roots:
        sfx = ROOT_SUFFIX[root_type]
        text += READ_DECL_NOTE.get(root_type, "")
        text += READ_DECL.replace("@SFX@", sfx).replace("@CLS@", model.emit[root_type]["name"])
    return text


def gen_read_entry(model, root_type, w):
    root = model.emit[root_type]
    sfx = ROOT_SUFFIX[root_type]
    covers = "Model%sCoversTarget" % sfx
    conds = [target_cond(ctx) for ctx in model.root_contexts(root_type)]
    if root_type == "tgGAEB":
        # 3.0 and 3.1 are read into the same model (input profiles); which of
        # their phases is readable decides LandrixGaebTargetIsSupported
        conds.append("(ATarget.Version in [gv30, gv31])")
        w("{ True if the generated model was built from the schema of ATarget, or")
        w("  ATarget is GAEB DA XML 3.0 or 3.1, read into the same model. }")
    else:
        w("{ True if the class tree of %s was built from the schema of ATarget. }" % root_type)
    w("function %s(const ATarget: TLandrixGaebTarget): Boolean;" % covers)
    w("begin")
    w("  Result := " + (" or\n    ".join(conds)) + ";")
    w("end;")
    w("")
    if root_type == model.roots[0]:
        w(READ_REJECT.rstrip("\n"))
        w("")
    other = ""
    for r in model.roots:
        if r == root_type:
            continue
        o = ROOT_SUFFIX[r]
        other += ("    if %s(ADetection.Target, False) then\n"
                  "      raise ELandrixGaebError.Create(TargetText(ADetection.Target) + ' is %s: read it with ' +\n"
                  "        'LandrixGaebXmlRead%sBuffer, LandrixGaebXmlRead%sStream or LandrixGaebXmlRead%sFile');\n"
                  % (ROOT_SUPPORTED[r], ROOT_KIND[r], o, o, o))
    w(READ_ENTRY.replace("@OTHER@", other).replace("@SFX@", sfx).replace("@CLS@", root["name"]).replace(
        "@PROC@", proc_name(root)).replace("@COVERS@", covers).replace(
        "@SUPPORTED@", ROOT_SUPPORTED[root_type]).rstrip("\n"))
    w("")


def gen_reader(model):
    out = []
    w = out.append
    w(HEADER)
    w("""{ GAEB DA XML reader: reads a document of a supported target (3.2 to 3.4;
  3.0 and 3.1 read only) into the syntax model (LandrixGaebXmlModel) with
  the pull reader of LandrixXml. The input is checked first (size limit,
  format, document type declaration, namespace, target; LandrixGaebDetect);
  what the reader does not accept raises ELandrixGaebError, XML that is not
  well-formed raises ELandrixXmlError with position. An element or
  attribute the model does not know becomes a diagnostic
  (LandrixGaebXmlReadBase) and reading goes on. What the model knows from
  another version or phase is read without a check against the target;
  the content model check (LandrixGaebXmlCheck) reports it.

  DE: GAEB-DA-XML-Leser: liest ein Dokument eines unterstuetzten Ziels
  (3.2 bis 3.4; 3.0 und 3.1 nur lesend) mit dem Pull-Reader von LandrixXml
  in das Syntaxmodell (LandrixGaebXmlModel). Zuerst wird die Eingabe
  geprueft (Groessengrenze, Format, Dokumenttyp-Deklaration, Namespace,
  Ziel; LandrixGaebDetect); was der Leser nicht annimmt, loest
  ELandrixGaebError aus, nicht wohlgeformtes XML ELandrixXmlError mit
  Position. Ein Element oder Attribut, das das Modell nicht kennt, wird
  eine Meldung (LandrixGaebXmlReadBase), und das Lesen geht weiter. Was
  das Modell aus einer anderen Version oder Phase kennt, wird ohne
  Pruefung gegen das Ziel gelesen; die Pruefung der Inhaltsmodelle
  (LandrixGaebXmlCheck) meldet es. }

{ API: stable. Covered by semantic versioning from release 1.0 on.
  DE: API: stabil. Ab Version 1.0 durch die semantische Versionierung
  abgedeckt. }

unit LandrixGaebXmlReader;

{$I LandrixGaeb.inc}

interface

uses
  SysUtils,
  Classes,
  LandrixGaebTypes,
  LandrixGaebDiagnostics,
  LandrixGaebDetect,
  LandrixGaebXmlModel;

""" + gen_read_decl(model) + """implementation

uses
  LandrixXmlBase,
  LandrixXmlReader,
  LandrixGaebXmlBase,
  LandrixGaebXmlReadBase;
""")
    infos = [model.emit[n] for n in sorted(model.emit, key=lambda k: model.emit[k]["name"].lower())
             if model.emit[n]["kind"] != "group"]
    for info in infos:
        w("procedure %s(C: TLandrixGaebXmlReadContext; O: %s); forward;" % (proc_name(info), info["name"]))
    w("")
    for info in infos:
        gen_read_proc(model, info, w)
    for root_type in model.roots:
        gen_read_entry(model, root_type, w)
    w("end.")
    return "\r\n".join("\n".join(out).split("\n")) + "\r\n"


# ---- profiles and writer ----

PROFILES_UNIT = os.path.join(ROOT, "source", "LandrixGaebXmlProfiles.pas")
WRITER_UNIT = os.path.join(ROOT, "source", "LandrixGaebXmlWriter.pas")
SLOT_FORBIDDEN = -1
SLOT_VALUE = -2
TEXT_CHILDREN = {"p", "span", "br"}


def load_merge_module():
    import importlib.util
    spec = importlib.util.spec_from_file_location("merge_gaeb", os.path.join(HERE, "merge-gaeb.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def slot_layout(info):
    """Slots of a class in order: (kind, member or attribute or child)."""
    slots = []
    for m in info["members"]:
        if m["kind"] == "base64" or (m["kind"] == "value" and not m["schema"]):
            slots.append(("content", m))
    for a in info["attributes"]:
        slots.append(("attr", a))
    for m in info["members"]:
        if m["kind"] == "children":
            for k in m["children"]:
                slots.append(("child", k))
        elif m["kind"] in ("value", "object", "list") and m["schema"]:
            slots.append(("member", m))
    return slots


def fraction_of(types, tname):
    if tname.startswith("xs:"):
        return -1
    t = types[tname]
    if t["kind"] == "complex":
        return fraction_of(types, t["simple"]) if "simple" in t else -1
    if t["kind"] != "simple" or t["base"] != "xs:decimal":
        return -1
    fd = t["facets"].get("fractionDigits")
    return int(fd) if fd is not None else -1


class Profiles(object):
    def __init__(self, model):
        self.model = model
        self.merge = load_merge_module()
        self.contexts = []
        for ctx in model.contexts:
            if not ctx["publish"]:
                continue
            path = os.path.join(HERE, "out", ctx["id"] + ".json")
            self.contexts.append((ctx, json.load(io.open(path, encoding="utf-8"))))
        self.rows = {}        # (class schema, type, ctx id) -> offset
        self.slots = []       # (row, fraction, comment)
        self.roots = []       # (ctx, offset)
        self.layouts = dict((n, slot_layout(i)) for n, i in model.emit.items())

    def shape(self, types, tname, group):
        s = self.merge.shape_of(types[tname].get("particle"), tname)
        if group:
            if s.group is None:
                fail("%s has no group" % tname)
            return s.group[0]
        return s

    def build(self):
        for ctx, data in self.contexts:
            root = self.row(data["root"]["type"], data["root"]["type"], ctx["id"], data["types"])
            self.roots.append((ctx, root))

    def row(self, cls, tname, cid, types):
        key = (cls, tname, cid)
        if key in self.rows:
            return self.rows[key]
        info = self.model.emit[cls]
        layout = self.layouts[cls]
        offset = len(self.slots)
        self.rows[key] = offset
        self.slots.extend([None] * len(layout))
        t = types[tname]
        is_group = info["kind"] == "group"
        shape = None
        if t["kind"] == "complex" and "simple" not in t:
            shape = self.shape(types, tname, is_group)
        attrs = {} if is_group else dict((a["name"], a["type"]) for a in t["attributes"])
        for i, (kind, m) in enumerate(layout):
            where = "%s %s %s" % (cid, cls, kind)
            if kind == "content":
                self.slots[offset + i] = (SLOT_VALUE, fraction_of(types, tname), "content")
            elif kind == "attr":
                if m["schema"] in attrs:
                    self.slots[offset + i] = (SLOT_VALUE, fraction_of(types, attrs[m["schema"]]), "@" + m["schema"])
                else:
                    self.slots[offset + i] = (SLOT_FORBIDDEN, -1, "@" + m["schema"])
            elif kind == "child":
                etype = None
                if shape is not None:
                    if m["schema"] in shape.child:
                        etype = shape.child[m["schema"]]
                    elif m["schema"] in shape.field:
                        etype = shape.field[m["schema"]][0]
                self.slots[offset + i] = self.slot_for(m, etype, cid, types, m["schema"])
            else:
                if m["schema"] == "#group":
                    if shape is not None and shape.group is not None:
                        child = self.row(m["type"], tname, cid, types)
                        self.slots[offset + i] = (child, -1, "group")
                    else:
                        self.slots[offset + i] = (SLOT_FORBIDDEN, -1, "group")
                    continue
                etype = shape.field[m["schema"]][0] if shape is not None and m["schema"] in shape.field else None
                self.slots[offset + i] = self.slot_for(m, etype, cid, types, m["schema"])
        return offset

    def slot_for(self, m, etype, cid, types, name):
        if etype is None:
            return (SLOT_FORBIDDEN, -1, name)
        simple = etype.startswith("xs:") or types[etype]["kind"] in ("simple", "union")
        if m.get("simple") or m.get("kind") == "value":
            if not simple:
                fail("%s: %s is complex in %s" % (name, etype, cid))
            return (SLOT_VALUE, fraction_of(types, etype), name)
        if simple:
            fail("%s: %s is simple in %s" % (name, etype, cid))
        cls = m["type"]
        return (self.row(cls, etype, cid, types), -1, name)


def gen_profiles(model, prof):
    out = []
    w = out.append
    w(HEADER)
    w("""{ Profiles of the GAEB DA XML targets of the syntax model: for every
  target (version, edition, phase) and every class as it appears there, one
  row of slots, one slot per attribute, element or child element name of the
  class. A slot tells whether the target allows the member, where the row of
  a complex child starts and how many fraction digits a bounded decimal has.
  Used by the writer and the check.

  DE: Profile der GAEB-DA-XML-Ziele des Syntaxmodells: fuer jedes Ziel
  (Version, Ausgabe, Phase) und jede Klasse, wie sie dort vorkommt, eine
  Zeile von Slots, ein Slot je Attribut, Element oder Kindelementname der
  Klasse. Ein Slot sagt, ob das Ziel das Mitglied erlaubt, wo die Zeile
  eines komplexen Kinds beginnt und wie viele Nachkommastellen eine
  begrenzte Dezimalzahl hat. Benutzt von Schreiber und Pruefung. }

{ API: internal. May change in any release, also after 1.0; use the
  stable units instead (see README).
  DE: API: intern. Kann sich in jeder Version aendern, auch nach 1.0;
  stattdessen die stabilen Units verwenden (siehe README). }

unit LandrixGaebXmlProfiles;

{$I LandrixGaeb.inc}

interface

uses
  LandrixGaebTypes;

const
  { Slot value: the member is not allowed in the target.
    DE: Slotwert: Das Mitglied ist im Ziel nicht erlaubt. }
  LandrixGaebXmlSlotForbidden = %d;
  { Slot value: allowed simple value (no row).
    DE: Slotwert: erlaubter einfacher Wert (keine Zeile). }
  LandrixGaebXmlSlotValue = %d;

type
  { One slot. Row: start of the child's row, or LandrixGaebXmlSlotForbidden,
    or LandrixGaebXmlSlotValue. Fraction: fraction digits of a bounded
    decimal, -1 otherwise.
    DE: Ein Slot. Row: Beginn der Zeile des Kinds oder
    LandrixGaebXmlSlotForbidden oder LandrixGaebXmlSlotValue. Fraction:
    Nachkommastellen einer begrenzten Dezimalzahl, sonst -1. }
  TLandrixGaebXmlSlot = record
    Row: Integer;
    Fraction: Integer;
  end;

const""" % (SLOT_FORBIDDEN, SLOT_VALUE))
    w("  { All slots of all targets. DE: Alle Slots aller Ziele. }")
    w("  LandrixGaebXmlSlots: array[0..%d] of TLandrixGaebXmlSlot = (" % (len(prof.slots) - 1))
    for i, (row, frac, comment) in enumerate(prof.slots):
        sep = "," if i < len(prof.slots) - 1 else ");"
        w("    (Row: %d; Fraction: %d)%s { %d %s }" % (row, frac, sep, i, comment))
    w("")
    w("""{ Start of the row of the root element for a target; -1 if the model has
  no profile for it.
  DE: Beginn der Zeile des Wurzelelements fuer ein Ziel; -1, wenn das
  Modell kein Profil dafuer hat. }
function LandrixGaebXmlTargetRow(const ATarget: TLandrixGaebTarget): Integer;

implementation

function LandrixGaebXmlTargetRow(const ATarget: TLandrixGaebTarget): Integer;
begin
  Result := -1;""")
    for ctx, offset in prof.roots:
        w("  if (ATarget.Version = gv%s) and (ATarget.Edition = ge%s) and (ATarget.Phase = gp%s) then" % (
            ctx["version"].replace(".", ""), ctx["edition"].replace("-", "_"), ctx["phase"].replace(".", "_")))
        w("    Result := %d;" % offset)
    w("end;")
    w("")
    w("end.")
    return "\r\n".join("\n".join(out).split("\n")) + "\r\n"


def write_proc(info):
    return "Write" + info["name"][len(CLASS_PREFIX):]


def is_mixed(info):
    for m in info["members"]:
        if m["kind"] == "children" and any(k["schema"] in TEXT_CHILDREN for k in m["children"]):
            return True
    return False


def value_write(m, slot, target, info):
    name = m["schema"]
    if info["schema"] == "tgGAEBInfo" and name in ("Version", "VersDate"):
        return ["  W.ValueText(ARow + %d, '%s', W.Target%s(%s.%s, %s.IsMarkedEmpty('%s')));" % (
            slot, name, name, target, m["name"], target, name)]
    if name == "DP" and m["type"] == "tgDP":
        return ["  W.ValueText(ARow + %d, 'DP', W.TargetDP(%s.%s, %s.IsMarkedEmpty('DP')));" % (
            slot, target, m["name"], target)]
    if m["vtype"] == "TLandrixGaebDecimal":
        return ["  if %s.%s.HasValue then" % (target, m["name"]),
                "    W.ValueDecimal(ARow + %d, '%s', %s.%s);" % (slot, name, target, m["name"])]
    if m["vtype"] == "TLandrixGaebDecimalText":
        return ["  if %s.%s.HasValue then" % (target, m["name"]),
                "    W.ValueDecimalText(ARow + %d, '%s', %s.%s);" % (slot, name, target, m["name"])]
    call = "ValueUtf8" if m["vtype"] == "TLandrixXmlUtf8" else "ValueText"
    return ["  if %s.%s <> '' then" % (target, m["name"]),
            "    W.%s(ARow + %d, '%s', %s.%s)" % (call, slot, name, target, m["name"]),
            "  else if %s.IsMarkedEmpty('%s') then" % (target, name),
            "    W.%s(ARow + %d, '%s', '');" % (call, slot, name)]


def gen_write_proc(model, prof, info, w):
    layout = prof.layouts[info["schema"]]
    slot_of = {}
    for i, (kind, m) in enumerate(layout):
        slot_of[(kind, id(m))] = i
    is_group = info["kind"] == "group"
    is_root = info["schema"] in ROOT_SUFFIX
    has_lists = any(m["kind"] in ("list", "children") for m in info["members"])
    has_children = any(m["kind"] == "children" for m in info["members"])
    if is_group:
        w("procedure %s(W: TLandrixGaebXmlWriteContext; O: %s; ARow: Integer);" % (write_proc(info), info["name"]))
    else:
        w("procedure %s(W: TLandrixGaebXmlWriteContext; O: %s; const AName: TLandrixXmlUtf8;" % (
            write_proc(info), info["name"]))
        w("  ARow: Integer);")
    if has_lists:
        w("var")
        w("  I: TLandrixGaebListIndex;")
        if has_children:
            w("  N: TLandrixGaebXmlNode;")
    w("begin")
    if not is_group:
        if is_root:
            w("  W.StartRoot(AName);")
        else:
            for m in info["members"]:
                if m["kind"] == "value" and not m["schema"] and m["vtype"] == "TLandrixGaebDecimal":
                    # an element whose decimal content does not fit is left
                    # out as a whole, not written empty
                    w("  if not W.ContentDecimalFits(ARow + %d, AName, O.Value) then" % slot_of[("content", id(m))])
                    w("    Exit;")
            w("  W.StartElement(AName, %s);" % ("True" if is_mixed(info) else "False"))
    for a in info["attributes"]:
        slot = slot_of[("attr", id(a))]
        if a["vtype"] == "TLandrixGaebDecimal":
            w("  if O.%s.HasValue then" % a["name"])
            w("    W.AttrDecimal(ARow + %d, '%s', O.%s);" % (slot, a["schema"], a["name"]))
        elif a["vtype"] == "TLandrixGaebDecimalText":
            w("  if O.%s.HasValue then" % a["name"])
            w("    W.AttrDecimalText(ARow + %d, '%s', O.%s);" % (slot, a["schema"], a["name"]))
        else:
            w("  if O.%s <> '' then" % a["name"])
            w("    W.AttrText(ARow + %d, '%s', O.%s)" % (slot, a["schema"], a["name"]))
            w("  else if O.IsMarkedEmpty('@%s') then" % a["schema"])
            w("    W.AttrText(ARow + %d, '%s', '');" % (slot, a["schema"]))
    for m in info["members"]:
        if m["kind"] == "base64":
            w("  W.ContentUtf8(O.Base64);")
        elif m["kind"] == "value" and not m["schema"]:
            slot = slot_of[("content", id(m))]
            if m["vtype"] == "TLandrixGaebDecimal":
                w("  W.ContentDecimal(ARow + %d, O.Value);" % slot)
            elif m["vtype"] == "TLandrixGaebDecimalText":
                w("  W.ContentDecimalText(O.Value);")
            else:
                w("  W.ContentText(O.Value);")
        elif m["kind"] == "value":
            for line in value_write(m, slot_of[("member", id(m))], "O", info):
                w(line)
        elif m["kind"] == "object":
            slot = slot_of[("member", id(m))]
            w("  if O.Has%s and W.Allowed(ARow + %d, '%s', False) then" % (m["name"], slot, m["schema"]))
            w("    %s(W, O.%s, '%s', W.ChildRow(ARow + %d));" % (
                write_proc(model.emit[m["type"]]), m["name"], m["schema"], slot))
        elif m["kind"] == "list":
            slot = slot_of[("member", id(m))]
            target = model.emit[m["type"]]
            label = m["schema"] if m["schema"] != "#group" else m["name"]
            w("  if O.Has%s then" % m["name"])
            w("    for I := 0 to O.%s.Count - 1 do" % m["name"])
            w("      if O.%s[I].IsPresent and W.Allowed(ARow + %d, '%s', False) then" % (m["name"], slot, label))
            if m["schema"] == "#group":
                w("        %s(W, O.%s[I], W.ChildRow(ARow + %d));" % (write_proc(target), m["name"], slot))
            else:
                w("        %s(W, O.%s[I], '%s', W.ChildRow(ARow + %d));" % (
                    write_proc(target), m["name"], m["schema"], slot))
        elif m["kind"] == "children":
            w("  if O.HasChildren then")
            w("    for I := 0 to O.Children.Count - 1 do")
            w("    begin")
            w("      N := O.Children[I];")
            w("      if not N.IsPresent then")
            w("        Continue;")
            first = True
            for k in m["children"]:
                slot = slot_of[("child", id(k))]
                kw = "if" if first else "else if"
                first = False
                if k["simple"]:
                    w("      %s (N is TLandrixGaebXmlValueNode) and (N.ElementName = '%s') then" % (kw, k["schema"]))
                    w("        W.ValueText(ARow + %d, '%s', TLandrixGaebXmlValueNode(N).Value)" % (slot, k["schema"]))
                else:
                    w("      %s (N is %s) and (N.ElementName = '%s') then" % (kw, k["cls"], k["schema"]))
                    w("      begin")
                    w("        if W.Allowed(ARow + %d, '%s', False) then" % (slot, k["schema"]))
                    w("          %s(W, %s(N), '%s', W.ChildRow(ARow + %d));" % (
                        write_proc(model.emit[k["type"]]), k["cls"], k["schema"], slot))
                    w("      end")
            w("      else")
            w("        W.BadChild(N.ElementName);")
            w("    end;")
    if not is_group:
        w("  W.EndElement;")
    w("end;")
    w("")



WRITE_DECL = """{ The document as UTF-8 for ATarget. Raises ELandrixGaebError if the target
  is not supported for writing or if the mode aborts (see
  TLandrixGaebXmlWriteMode), ELandrixXmlError if a value holds characters
  XML cannot carry. ADiagnostics may be nil.
  DE: Das Dokument als UTF-8 fuer ATarget. Loest ELandrixGaebError aus, wenn
  das Ziel nicht geschrieben werden kann oder der Modus abbricht (siehe
  TLandrixGaebXmlWriteMode), ELandrixXmlError, wenn ein Wert Zeichen
  enthaelt, die XML nicht tragen kann. ADiagnostics darf nil sein. }
function LandrixGaebXmlWrite@SFX@Utf8(ADocument: @CLS@; const ATarget: TLandrixGaebTarget;
  const AOptions: TLandrixGaebXmlWriteOptions; ADiagnostics: TLandrixGaebDiagnostics): TLandrixXmlUtf8;

{ Writes like LandrixGaebXmlWrite@SFX@Utf8, but never aborts for the mode:
  problems are only reported and counted (AErrors, AWarnings; with
  AOptions.Check including the errors of the check of the output). Raises
  only for targets that cannot be written and values XML cannot carry.
  DE: Schreibt wie LandrixGaebXmlWrite@SFX@Utf8, bricht aber nie wegen des
  Modus ab: Probleme werden nur gemeldet und gezaehlt (AErrors, AWarnings;
  mit AOptions.Check einschliesslich der Fehler der Pruefung der Ausgabe).
  Loest nur fuer Ziele aus, die nicht geschrieben werden koennen, und fuer
  Werte, die XML nicht tragen kann. }
function LandrixGaebXmlWrite@SFX@Collect(ADocument: @CLS@; const ATarget: TLandrixGaebTarget;
  const AOptions: TLandrixGaebXmlWriteOptions; ADiagnostics: TLandrixGaebDiagnostics;
  out AErrors, AWarnings: Integer): TLandrixXmlUtf8;

{ Writes the document to a stream (at its position).
  DE: Schreibt das Dokument in einen Stream (an seiner Position). }
procedure LandrixGaebXmlWrite@SFX@Stream(ADocument: @CLS@; const ATarget: TLandrixGaebTarget;
  AStream: TStream; const AOptions: TLandrixGaebXmlWriteOptions; ADiagnostics: TLandrixGaebDiagnostics);

{ Writes the document to a file; the file is only created when writing
  succeeds.
  DE: Schreibt das Dokument in eine Datei; die Datei wird nur angelegt,
  wenn das Schreiben gelingt. }
procedure LandrixGaebXmlWrite@SFX@File(ADocument: @CLS@; const ATarget: TLandrixGaebTarget;
  const AFileName: string; const AOptions: TLandrixGaebXmlWriteOptions;
  ADiagnostics: TLandrixGaebDiagnostics);

"""

# comment in front of the entry points of a root other than tgGAEB
WRITE_DECL_NOTE = {
    "tgGAEBQD": """{ Quantity determination (X31, root type tgGAEBQD): the same four entry
  points for a document whose root holds QtyDeterm instead of Award. A
  target of another phase raises ELandrixGaebError here, an X31 target
  raises it in LandrixGaebXmlWriteUtf8.
  DE: Mengenermittlung (X31, Wurzeltyp tgGAEBQD): dieselben vier Einstiege
  fuer ein Dokument, dessen Wurzel QtyDeterm statt Award enthaelt. Ein Ziel
  einer anderen Phase loest hier ELandrixGaebError aus, ein X31-Ziel in
  LandrixGaebXmlWriteUtf8. }

""",
}

WRITE_ENTRY = """function LandrixGaebXmlWrite@SFX@Collect(ADocument: @CLS@; const ATarget: TLandrixGaebTarget;
  const AOptions: TLandrixGaebXmlWriteOptions; ADiagnostics: TLandrixGaebDiagnostics;
  out AErrors, AWarnings: Integer): TLandrixXmlUtf8;
var
  Row: Integer;
  Writer: TLandrixXmlWriter;
  Context: TLandrixGaebXmlWriteContext;
begin
  Row := LandrixGaebXmlTargetRow(ATarget);
  if (Row < 0) or not @COVERS@(ATarget) or
    not @SUPPORTED@(ATarget, True) then
    raise ELandrixGaebError.Create('GAEB DA XML ' +
      LandrixXmlUtf8ToString(LandrixGaebVersionToText(ATarget.Version)) + ' ' +
      LandrixXmlUtf8ToString(LandrixGaebEditionToText(ATarget.Edition)) + ' DA' +
      LandrixXmlUtf8ToString(LandrixGaebPhaseToDP(ATarget.Phase)) +
      ' is not supported for writing');
  Writer := TLandrixXmlWriter.Create;
  try
    Writer.WriteBom := AOptions.WriteBom;
    Writer.Indent := AOptions.Indent;
    if AOptions.CrLf then
      Writer.LineBreak := xlbCRLF
    else
      Writer.LineBreak := xlbLF;
    Context := TLandrixGaebXmlWriteContext.Create(Writer, AOptions, ATarget, ADiagnostics);
    try
      @PROC@(Context, ADocument, 'GAEB', Row);
      Writer.EndDocument;
      AErrors := Context.Errors;
      AWarnings := Context.Warnings;
    finally
      Context.Free;
    end;
    Result := Writer.AsUtf8;
  finally
    Writer.Free;
  end;
  if AOptions.Check then
    Inc(AErrors, CheckErrors(Result, ATarget, ADiagnostics));
end;

function LandrixGaebXmlWrite@SFX@Utf8(ADocument: @CLS@; const ATarget: TLandrixGaebTarget;
  const AOptions: TLandrixGaebXmlWriteOptions; ADiagnostics: TLandrixGaebDiagnostics): TLandrixXmlUtf8;
var
  Errors, Warnings: Integer;
  Failed: Boolean;
begin
  Result := LandrixGaebXmlWrite@SFX@Collect(ADocument, ATarget, AOptions, ADiagnostics, Errors, Warnings);
  case AOptions.Mode of
    gwmStrict:
      Failed := (Errors > 0) or (Warnings > 0);
    gwmNormal:
      Failed := Errors > 0;
  else
    Failed := False;
  end;
  if Failed then
  begin
    Result := '';
    raise ELandrixGaebError.Create('document not written: ' + IntToStr(Errors) +
      ' error(s), ' + IntToStr(Warnings) + ' warning(s) (see diagnostics)');
  end;
end;

procedure LandrixGaebXmlWrite@SFX@Stream(ADocument: @CLS@; const ATarget: TLandrixGaebTarget;
  AStream: TStream; const AOptions: TLandrixGaebXmlWriteOptions; ADiagnostics: TLandrixGaebDiagnostics);
var
  S: TLandrixXmlUtf8;
begin
  S := LandrixGaebXmlWrite@SFX@Utf8(ADocument, ATarget, AOptions, ADiagnostics);
  if S <> '' then
    AStream.WriteBuffer(S[1], Length(S));
end;

procedure LandrixGaebXmlWrite@SFX@File(ADocument: @CLS@; const ATarget: TLandrixGaebTarget;
  const AFileName: string; const AOptions: TLandrixGaebXmlWriteOptions;
  ADiagnostics: TLandrixGaebDiagnostics);
var
  S: TLandrixXmlUtf8;
  Stream: TFileStream;
begin
  S := LandrixGaebXmlWrite@SFX@Utf8(ADocument, ATarget, AOptions, ADiagnostics);
  Stream := TFileStream.Create(AFileName, fmCreate);
  try
    if S <> '' then
      Stream.WriteBuffer(S[1], Length(S));
  finally
    Stream.Free;
  end;
end;

"""


def gen_write_decl(model):
    text = ""
    for root_type in model.roots:
        text += WRITE_DECL_NOTE.get(root_type, "")
        text += WRITE_DECL.replace("@SFX@", ROOT_SUFFIX[root_type]).replace(
            "@CLS@", model.emit[root_type]["name"])
    return text


def gen_write_entry(model, root_type, w):
    root = model.emit[root_type]
    sfx = ROOT_SUFFIX[root_type]
    covers = "Model%sCoversTarget" % sfx
    w("{ True if the class tree of %s was built from the schema of ATarget. }" % root_type)
    w("function %s(const ATarget: TLandrixGaebTarget): Boolean;" % covers)
    w("begin")
    w("  Result := " + (" or\n    ".join(target_cond(ctx) for ctx in model.root_contexts(root_type))) + ";")
    w("end;")
    w("")
    w(WRITE_ENTRY.replace("@SFX@", sfx).replace("@CLS@", root["name"]).replace(
        "@PROC@", write_proc(root)).replace("@COVERS@", covers).replace(
        "@SUPPORTED@", ROOT_SUPPORTED[root_type]).rstrip("\n"))
    w("")


def gen_writer(model, prof):
    out = []
    w = out.append
    w(HEADER)
    w("""{ GAEB DA XML writer: writes the syntax model (LandrixGaebXmlModel) for a
  target (version, edition, phase) with the streaming writer of LandrixXml.
  Elements are written in schema order and only if present; what the target
  does not allow is reported (LandrixGaebXmlWriteBase). Namespace, Version,
  VersDate and DP come from the target only. Mandatory elements, choices
  and value facets are checked by LandrixGaebCheck, not here. Nothing is
  written to the destination when the mode aborts.

  DE: GAEB-DA-XML-Schreiber: schreibt das Syntaxmodell
  (LandrixGaebXmlModel) fuer ein Ziel (Version, Ausgabe, Phase) mit dem
  Streaming-Writer von LandrixXml. Elemente werden in Schemareihenfolge und
  nur wenn vorhanden geschrieben; was das Ziel nicht erlaubt, wird gemeldet
  (LandrixGaebXmlWriteBase). Namespace, Version, VersDate und DP kommen
  allein aus dem Ziel. Pflichtelemente, Choices und Wertfacetten prueft
  LandrixGaebCheck, nicht dieser Schreiber. Bricht der Modus ab, wird am
  Ziel nichts geschrieben. }

{ API: stable. Covered by semantic versioning from release 1.0 on.
  DE: API: stabil. Ab Version 1.0 durch die semantische Versionierung
  abgedeckt. }

unit LandrixGaebXmlWriter;

{$I LandrixGaeb.inc}

interface

uses
  SysUtils,
  Classes,
  LandrixXmlBase,
  LandrixGaebTypes,
  LandrixGaebDiagnostics,
  LandrixGaebXmlModel;

""" + gen_write_decl(model) + """implementation

uses
  LandrixXmlWriter,
  LandrixGaebXmlBase,
  LandrixGaebXmlProfiles,
  LandrixGaebXmlWriteBase,
  LandrixGaebXmlCheck;
""")
    infos = [model.emit[n] for n in sorted(model.emit, key=lambda k: model.emit[k]["name"].lower())]
    for info in infos:
        if info["kind"] == "group":
            w("procedure %s(W: TLandrixGaebXmlWriteContext; O: %s; ARow: Integer); forward;" % (
                write_proc(info), info["name"]))
        else:
            w("procedure %s(W: TLandrixGaebXmlWriteContext; O: %s; const AName: TLandrixXmlUtf8;" % (
                write_proc(info), info["name"]))
            w("  ARow: Integer); forward;")
    w("")
    for info in infos:
        gen_write_proc(model, prof, info, w)
    w("""{ Checks the output against ATarget; the number of errors it found (each
  is one diagnostic of severity gsError). }
function CheckErrors(const AOutput: TLandrixXmlUtf8; const ATarget: TLandrixGaebTarget;
  ADiagnostics: TLandrixGaebDiagnostics): Integer;
var
  Diags: TLandrixGaebDiagnostics;
  I, First: TLandrixGaebListIndex;
begin
  Diags := ADiagnostics;
  if Diags = nil then
    Diags := TLandrixGaebDiagnostics.Create;
  try
    First := Diags.Count;
    Result := 0;
    if LandrixGaebXmlCheckTarget(Pointer(AOutput), Length(AOutput), ATarget, Diags) then
      Exit;
    for I := First to Diags.Count - 1 do
      if Diags[I].Severity >= gsError then
        Inc(Result);
  finally
    if ADiagnostics = nil then
      Diags.Free;
  end;
end;
""")
    for root_type in model.roots:
        gen_write_entry(model, root_type, w)
    w("end.")
    return "\r\n".join("\n".join(out).split("\n")) + "\r\n"


GRAMMAR_UNIT = os.path.join(ROOT, "source", "LandrixGaebXmlGrammar.pas")

FACETS = {"length": "xsfLength", "minLength": "xsfMinLength", "maxLength": "xsfMaxLength",
          "maxInclusive": "xsfMaxInclusive", "maxExclusive": "xsfMaxExclusive",
          "minInclusive": "xsfMinInclusive", "minExclusive": "xsfMinExclusive",
          "totalDigits": "xsfTotalDigits", "fractionDigits": "xsfFractionDigits",
          "whiteSpace": "xsfWhiteSpace"}


class Grammar(object):
    """Tables for the content model check (stage 2) of the published
    contexts: types, attributes, simple types with facets and one DFA per
    content model. Types that are equal in several contexts (also through
    the types they use) share their rows."""

    def __init__(self, contexts):
        self.contexts = contexts      # [(ctx, data)]
        self.names = set()
        self.texts = []
        self.text_index = {}
        self.simples = []             # dict rows
        self.facets = []              # (facet, text)
        self.members = []
        self.types = []               # dict rows
        self.attrs = []               # (name, simple, required)
        self.states = []              # (first, count, final)
        self.trans = []               # (name, next, type)
        self.roots = []               # (ctx, type row)
        self.simple_of = {}           # class -> simple row
        self.type_of = {}             # class -> type row

    # ---- equal types across contexts ----

    def node_def(self, node):
        ci, name = node
        if ci is None:
            return ("x", name), []
        t = self.contexts[ci][1]["types"][name]
        ref = lambda n: (None, n) if n.startswith("xs:") else (ci, n)
        if t["kind"] == "simple":
            return ("s", t["base"], sorted(t["facets"].items()), t.get("enumeration"),
                    t.get("patterns")), [ref(t["base"])]
        if t["kind"] == "union":
            return ("u",), [ref(m) for m in t["members"]]
        refs = []
        if "simple" in t:
            refs.append(ref(t["simple"]))
        attrs = []
        for a in t["attributes"]:
            attrs.append((a["name"], a["use"]))
            refs.append(ref(a["type"]))

        def shape(p):
            if p is None:
                return None
            if p["k"] == "element":
                refs.append(ref(p["type"]))
                return ("e", p["name"], p["min"], p["max"])
            return (p["k"], p["min"], p["max"], [shape(i) for i in p["items"]])
        return ("c", t.get("mixed", False), "simple" in t, attrs, shape(t.get("particle"))), refs

    def partition(self):
        nodes = set()
        for ci, (ctx, data) in enumerate(self.contexts):
            for name in data["types"]:
                nodes.add((ci, name))
        defs = {}
        todo = list(nodes)
        while todo:
            n = todo.pop()
            if n in defs:
                continue
            defs[n] = self.node_def(n)
            todo.extend(r for r in defs[n][1] if r not in defs)
        key = dict((n, json.dumps(d[0], sort_keys=True)) for n, d in defs.items())
        count = len(set(key.values()))
        while True:
            ids = dict((k, i) for i, k in enumerate(sorted(set(key.values()))))
            cls = dict((n, ids[key[n]]) for n in defs)
            key = dict((n, json.dumps([cls[n], [cls[r] for r in defs[n][1]]])) for n in defs)
            new_count = len(set(key.values()))
            if new_count == count:
                break
            count = new_count
        self.cls = cls
        self.defs = defs

    # ---- rows ----

    def text(self, s):
        if any(ord(ch) > 127 for ch in s):
            fail("non-ASCII schema text %r" % s)
        if s not in self.text_index:
            self.text_index[s] = len(self.texts)
            self.texts.append(s)
        return self.text_index[s]

    def simple_row(self, node):
        c = self.cls[node]
        if c in self.simple_of:
            return self.simple_of[c]
        ci, name = node
        if ci is None:
            row = len(self.simples)
            self.simples.append({"base": -1, "builtin": self.text(name[3:]), "union": False,
                                 "first": 0, "count": 0, "comment": name})
            self.simple_of[c] = row
            return row
        t = self.contexts[ci][1]["types"][name]
        if t["kind"] == "complex":
            fail("%s is complex, a simple type was expected" % name)
        if t["kind"] == "union":
            members = [self.simple_row(r) for r in self.defs[node][1]]
            row = len(self.simples)
            self.simples.append({"base": -1, "builtin": -1, "union": True,
                                 "first": len(self.members), "count": len(members), "comment": name})
            self.members.extend(members)
            self.simple_of[c] = row
            return row
        if not t["base"].startswith("xs:"):
            fail("%s: simple base %s is not built in" % (name, t["base"]))
        base = self.simple_row((None, t["base"]))
        steps = t.get("patterns") or [[]]
        for i, step in enumerate(steps):
            facets = []
            if i == 0:
                for k, v in sorted(t["facets"].items()):
                    if k not in FACETS:
                        fail("%s: facet %s not supported" % (name, k))
                    facets.append((FACETS[k], self.text(v)))
                for v in t.get("enumeration") or []:
                    facets.append(("xsfEnumeration", self.text(v)))
            for pat in step:
                facets.append(("xsfPattern", self.text(pat)))
            row = len(self.simples)
            self.simples.append({"base": base, "builtin": -1, "union": False,
                                 "first": len(self.facets), "count": len(facets),
                                 "comment": name if i == len(steps) - 1 else "%s (pattern %d)" % (name, i + 1)})
            self.facets.extend(facets)
            base = row
        self.simple_of[c] = base
        return base

    def type_row(self, node):
        c = self.cls[node]
        if c in self.type_of:
            return self.type_of[c]
        ci, name = node
        row = len(self.types)
        self.types.append(None)
        self.type_of[c] = row
        t = None if ci is None else self.contexts[ci][1]["types"][name]
        if t is None or t["kind"] != "complex":
            self.types[row] = {"simple": self.simple_row(node), "mixed": False, "first": 0,
                               "count": 0, "start": -1, "comment": name}
            return row
        refs = list(self.defs[node][1])
        simple = self.simple_row(refs.pop(0)) if "simple" in t else -1
        attrs = []
        for a in t["attributes"]:
            self.names.add(a["name"])
            attrs.append((a["name"], self.simple_row(refs.pop(0)), a["use"] == "required"))
        start = -1
        if t.get("particle") is not None:
            start = self.dfa(t["particle"], refs, name)
        self.types[row] = {"simple": simple, "mixed": bool(t.get("mixed")), "first": len(self.attrs),
                           "count": len(attrs), "start": start, "comment": name}
        self.attrs.extend(attrs)
        return row

    # ---- content models: Thompson NFA, then subset construction ----

    def dfa(self, particle, refs, tname):
        eps = []
        edges = []

        def state():
            eps.append([])
            edges.append([])
            return len(eps) - 1

        decls = []

        def collect(p):
            if p["k"] == "element":
                decls.append((p["name"], refs.pop(0)))
            else:
                for i in p["items"]:
                    collect(i)
        collect(particle)
        labels = {}
        for name, ref in decls:
            self.names.add(name)
            if labels.setdefault(name, ref) != ref and self.cls[labels[name]] != self.cls[ref]:
                fail("%s: element %s with two different types" % (tname, name))

        def once(p):
            s, e = state(), state()
            if p["k"] == "element":
                edges[s].append((p["name"], e))
            elif p["k"] == "sequence":
                cur = s
                for i in p["items"]:
                    a, b = frag(i)
                    eps[cur].append(a)
                    cur = b
                eps[cur].append(e)
            else:
                for i in p["items"]:
                    a, b = frag(i)
                    eps[s].append(a)
                    eps[b].append(e)
            return s, e

        def frag(p):
            s = state()
            cur = s
            for _ in range(p["min"]):
                a, b = once(p)
                eps[cur].append(a)
                cur = b
            if p["max"] == -1:
                loop = state()
                eps[cur].append(loop)
                a, b = once(p)
                eps[loop].append(a)
                eps[b].append(loop)
                cur = loop
            else:
                end = state()
                for _ in range(p["max"] - p["min"]):
                    a, b = once(p)
                    eps[cur].append(a)
                    eps[cur].append(end)
                    cur = b
                eps[cur].append(end)
                cur = end
            return s, cur

        start, final = frag(particle)

        def closure(states):
            seen = set(states)
            todo = list(states)
            while todo:
                for n in eps[todo.pop()]:
                    if n not in seen:
                        seen.add(n)
                        todo.append(n)
            return frozenset(seen)

        first = closure([start])
        index = {first: 0}
        order = [first]
        rows = []
        i = 0
        while i < len(order):
            cur = order[i]
            moves = {}
            for s in cur:
                for name, n in edges[s]:
                    moves.setdefault(name, set()).add(n)
            out = []
            for name in sorted(moves):
                nxt = closure(moves[name])
                if nxt not in index:
                    index[nxt] = len(order)
                    order.append(nxt)
                out.append((name, index[nxt]))
            rows.append((out, final in cur))
            i += 1
        base = len(self.states)
        # rows are appended before the child types (they recurse and add states)
        pending = []
        for out, accept in rows:
            self.states.append([len(self.trans), len(out), accept])
            for name, nxt in out:
                self.trans.append([name, base + nxt, None])
                pending.append((len(self.trans) - 1, labels[name]))
        for t, ref in pending:
            self.trans[t][2] = self.type_row(ref)
        if len(rows) > 200:
            fail("%s: content model with %d states" % (tname, len(rows)))
        return base

    def build(self):
        self.partition()
        for ci, (ctx, data) in enumerate(self.contexts):
            self.names.add(data["root"]["name"])
            self.roots.append((ctx, data["root"]["name"], self.type_row((ci, data["root"]["type"]))))
        if len(set(r[1] for r in self.roots)) != 1:
            fail("contexts with different root names")
        self.names = sorted(self.names)
        self.name_index = dict((n, i) for i, n in enumerate(self.names))


def pascal_bool(b):
    return "True" if b else "False"


def gen_grammar(g):
    out = []
    w = out.append
    w(HEADER)
    w("""{ Grammar of the published GAEB DA XML targets for the content model check
  (stage 2, LandrixGaebXmlCheck), generated from the context descriptions of
  the schemas: one type row per element type, its attributes, its simple
  type with facets and a deterministic automaton (DFA) for its element
  content. Rows that are equal in several targets are shared.

  DE: Grammatik der veroeffentlichten GAEB-DA-XML-Ziele fuer die Pruefung
  der Inhaltsmodelle (Stufe 2, LandrixGaebXmlCheck), generiert aus den
  Kontextbeschreibungen der Schemas: eine Typzeile je Elementtyp, seine
  Attribute, sein einfacher Typ mit Facetten und ein deterministischer
  Automat (DFA) fuer seinen Elementinhalt. Zeilen, die in mehreren Zielen
  gleich sind, werden geteilt. }

{ API: internal. May change in any release, also after 1.0; use the
  stable units instead (see README).
  DE: API: intern. Kann sich in jeder Version aendern, auch nach 1.0;
  stattdessen die stabilen Units verwenden (siehe README). }

unit LandrixGaebXmlGrammar;

{$I LandrixGaeb.inc}

interface

uses
  LandrixXmlBase,
  LandrixXmlXsdTypes,
  LandrixGaebTypes;

type
  { A simple type: a built-in type (Builtin), a restriction of Base with
    the facets First..First+Count-1, or a union of the members
    First..First+Count-1.
    DE: Ein einfacher Typ: ein eingebauter Typ (Builtin), eine
    Einschraenkung von Base mit den Facetten First..First+Count-1 oder eine
    Vereinigung der Glieder First..First+Count-1. }
  TLandrixGaebXmlGrammarSimple = record
    { Simple row restricted by this type, -1 otherwise.
      DE: Einfache Zeile, die dieser Typ einschraenkt, sonst -1. }
    Base: Integer;
    { Text with the local name of a built-in XSD type, -1 otherwise.
      DE: Text mit dem lokalen Namen eines eingebauten XSD-Typs, sonst -1. }
    Builtin: Integer;
    { True for a union. DE: True fuer eine Vereinigung. }
    Union: Boolean;
    First: Integer;
    Count: Integer;
  end;

  { A facet with its value text. DE: Eine Facette mit ihrem Werttext. }
  TLandrixGaebXmlGrammarFacet = record
    Facet: TLandrixXmlXsdFacet;
    Value: Integer;
  end;

  { An element type. Simple: simple row of the text content (simple type or
    simple content), -1 for element content; Mixed: text between children
    allowed; attributes First..First+Count-1; Start: start state of the
    content model, -1 if the type has no element content.
    DE: Ein Elementtyp. Simple: einfache Zeile des Textinhalts (einfacher
    Typ oder einfacher Inhalt), -1 bei Elementinhalt; Mixed: Text zwischen
    Kindern erlaubt; Attribute First..First+Count-1; Start: Startzustand
    des Inhaltsmodells, -1, wenn der Typ keinen Elementinhalt hat. }
  TLandrixGaebXmlGrammarType = record
    Simple: Integer;
    Mixed: Boolean;
    First: Integer;
    Count: Integer;
    Start: Integer;
  end;

  { An attribute: name, simple row, required.
    DE: Ein Attribut: Name, einfache Zeile, Pflicht. }
  TLandrixGaebXmlGrammarAttr = record
    Name: Integer;
    Simple: Integer;
    Required: Boolean;
  end;

  { A state of a content model: transitions First..First+Count-1; Final:
    the content may end here.
    DE: Ein Zustand eines Inhaltsmodells: Uebergaenge First..First+Count-1;
    Final: der Inhalt darf hier enden. }
  TLandrixGaebXmlGrammarState = record
    First: Integer;
    Count: Integer;
    Final: Boolean;
  end;

  { A transition: child element name, next state, type row of the child.
    DE: Ein Uebergang: Name des Kindelements, naechster Zustand, Typzeile
    des Kinds. }
  TLandrixGaebXmlGrammarTrans = record
    Name: Integer;
    Next: Integer;
    ElementType: Integer;
  end;
""")
    def table(name, typ, rows, fmt, comment=None):
        if not rows:
            fail("empty table %s" % name)
        w("  %s: array[0..%d] of %s = (" % (name, len(rows) - 1, typ))
        for i, r in enumerate(rows):
            sep = "," if i < len(rows) - 1 else ");"
            c = comment(i, r) if comment else str(i)
            w("    %s%s { %s }" % (fmt(r), sep, c))
        w("")

    w("const")
    w("  { Local name of the root element. DE: Lokaler Name des Wurzelelements. }")
    w("  LandrixGaebXmlGrammarRootName = '%s';" % g.roots[0][1])
    w("")
    w("  { Element and attribute names, sorted by bytes (binary search).")
    w("    DE: Element- und Attributnamen, nach Bytes sortiert (binaere Suche). }")
    w("  LandrixGaebXmlGrammarNames: array[0..%d] of TLandrixXmlUtf8 = (" % (len(g.names) - 1))
    for i, n in enumerate(g.names):
        w("    '%s'%s { %d }" % (n, "," if i < len(g.names) - 1 else ");", i))
    w("")
    w("  { Facet values and names of built-in types. DE: Facettenwerte und Namen")
    w("    eingebauter Typen. }")
    w("  LandrixGaebXmlGrammarTexts: array[0..%d] of TLandrixXmlUtf8 = (" % (len(g.texts) - 1))
    for i, s in enumerate(g.texts):
        w("    '%s'%s { %d }" % (s.replace("'", "''"), "," if i < len(g.texts) - 1 else ");", i))
    w("")
    w("  { Simple types. DE: Einfache Typen. }")
    table("LandrixGaebXmlGrammarSimples", "TLandrixGaebXmlGrammarSimple", g.simples,
          lambda r: "(Base: %d; Builtin: %d; Union: %s; First: %d; Count: %d)" % (
              r["base"], r["builtin"], pascal_bool(r["union"]), r["first"], r["count"]),
          lambda i, r: "%d %s" % (i, r["comment"]))
    w("  { Facets of the simple types. DE: Facetten der einfachen Typen. }")
    table("LandrixGaebXmlGrammarFacets", "TLandrixGaebXmlGrammarFacet", g.facets,
          lambda r: "(Facet: %s; Value: %d)" % r)
    w("  { Members of unions. DE: Glieder von Vereinigungen. }")
    w("  LandrixGaebXmlGrammarMembers: array[0..%d] of Integer = (%s);" % (
        len(g.members) - 1, ", ".join(str(m) for m in g.members)))
    w("")
    w("  { Element types. DE: Elementtypen. }")
    table("LandrixGaebXmlGrammarTypes", "TLandrixGaebXmlGrammarType", g.types,
          lambda r: "(Simple: %d; Mixed: %s; First: %d; Count: %d; Start: %d)" % (
              r["simple"], pascal_bool(r["mixed"]), r["first"], r["count"], r["start"]),
          lambda i, r: "%d %s" % (i, r["comment"]))
    w("  { Attributes. DE: Attribute. }")
    table("LandrixGaebXmlGrammarAttrs", "TLandrixGaebXmlGrammarAttr", g.attrs,
          lambda r: "(Name: %d; Simple: %d; Required: %s)" % (g.name_index[r[0]], r[1], pascal_bool(r[2])),
          lambda i, r: "%d %s" % (i, r[0]))
    w("  { States of the content models. DE: Zustaende der Inhaltsmodelle. }")
    table("LandrixGaebXmlGrammarStates", "TLandrixGaebXmlGrammarState", g.states,
          lambda r: "(First: %d; Count: %d; Final: %s)" % (r[0], r[1], pascal_bool(r[2])))
    w("  { Transitions. DE: Uebergaenge. }")
    table("LandrixGaebXmlGrammarTransitions", "TLandrixGaebXmlGrammarTrans", g.trans,
          lambda r: "(Name: %d; Next: %d; ElementType: %d)" % (g.name_index[r[0]], r[1], r[2]),
          lambda i, r: "%d %s" % (i, r[0]))
    w("""{ Type row of the root element for a target; -1 if the grammar has none.
  DE: Typzeile des Wurzelelements fuer ein Ziel; -1, wenn die Grammatik
  keine hat. }
function LandrixGaebXmlGrammarRoot(const ATarget: TLandrixGaebTarget): Integer;

implementation

function LandrixGaebXmlGrammarRoot(const ATarget: TLandrixGaebTarget): Integer;
begin
  Result := -1;""")
    for ctx, _, row in g.roots:
        w("  if (ATarget.Version = gv%s) and (ATarget.Edition = ge%s) and (ATarget.Phase = gp%s) then" % (
            ctx["version"].replace(".", ""), ctx["edition"].replace("-", "_"), ctx["phase"].replace(".", "_")))
        w("    Result := %d;" % row)
    w("end;")
    w("")
    w("end.")
    return "\r\n".join("\n".join(out).split("\n")) + "\r\n"


COMPARE_UNIT = os.path.join(ROOT, "tests", "LandrixGaebTestXmlCompare.pas")


def cmp_proc(info):
    return "Cmp" + info["name"][len(CLASS_PREFIX):]


# children of a text container: compared as plain text in the acceptance mode
TEXT_CONTAINER_CHILDREN = {"Text", "TextComplement", "TextOutlTxt"}


def is_text_container(info):
    if is_mixed(info):
        return True
    for m in info["members"]:
        if m["kind"] == "children" and any(k["schema"] in TEXT_CONTAINER_CHILDREN for k in m["children"]):
            return True
    return False


def oth_proc(info):
    return "Oth" + info["name"][len(CLASS_PREFIX):]


# attributes of text elements that only format (not compared in the acceptance
# mode); ID and IDRef are generated; Empty is not compared (see AcceptText)
FORMAT_ATTRS = {"class", "style", "align", "valign", "width", "height", "border", "hspace", "vspace",
                "cellpadding", "frame", "textWidth", "type", "start", "ID", "IDRef", "Empty"}


# elements that structure or format a text: no type mark in the acceptance
# collectors (the plain text compares their effect)
TEXT_LAYOUT = {"p", "div", "span", "br", "ul", "ol", "li", "table", "tbody", "thead", "tr", "td", "th",
               "Text", "TextOutlTxt"}


def gen_other(w, infos, model):
    """Collectors for CompareGaebModelsAccept: every value, Base64 and
    non-text child and every attribute below a node, except the text of
    spans (compared as plain text), formatting attributes (FORMAT_ATTRS) and
    style sheets; a text complement is enclosed in #7 and #8 so that what it
    holds stays its own."""
    span = CLASS_PREFIX + "Span"
    skipped = {CLASS_PREFIX + "Style"}

    def own(info, m):
        return (m["kind"] == "value" and info["name"] != span) or m["kind"] in ("base64", "children")

    def attrs(info):
        return [a for a in info["attributes"] if a["schema"] not in FORMAT_ATTRS]

    # classes whose collector does something (fixpoint over objects and lists)
    infos = [i for i in infos if i["name"] not in skipped]
    active = set(i["name"] for i in infos if attrs(i) or any(own(i, m) for m in i["members"]))
    changed = True
    while changed:
        changed = False
        for i in infos:
            if i["name"] in active:
                continue
            if any(m["kind"] in ("object", "list") and model.emit[m["type"]]["name"] in active
                   for m in i["members"]):
                active.add(i["name"])
                changed = True
    infos = [i for i in infos if i["name"] in active]
    for info in infos:
        w("procedure %s(A: %s; var S: TLandrixGaebString); forward;" % (oth_proc(info), info["name"]))
    w("")
    w("procedure OthNode(ANode: TLandrixGaebXmlNode; var S: TLandrixGaebString);")
    w("begin")
    w("  if ANode = nil then")
    w("    Exit;")
    w("  if ANode is TLandrixGaebXmlTextNode then")
    w("    Exit;")
    w("  if ANode is TLandrixGaebXmlValueNode then")
    w("  begin")
    w("    if ANode.ElementName <> 'br' then")
    w("      S := S + #5 + LandrixXmlUtf8ToWide(ANode.ElementName) + #6 + TLandrixGaebXmlValueNode(ANode).Value;")
    w("    Exit;")
    w("  end;")
    w("  if ANode is TLandrixGaebXmlTextComplement then")
    w("    S := S + #7;")
    first = True
    for info in infos:
        w("  %sif ANode is %s then" % ("" if first else "else ", info["name"]))
        w("    %s(%s(ANode), S)" % (oth_proc(info), info["name"]))
        first = False
    w("  ;")
    w("  if ANode is TLandrixGaebXmlTextComplement then")
    w("    S := S + #8;")
    w("end;")
    w("")
    for info in infos:
        name = info["name"]
        lists = [m for m in info["members"] if m["kind"] == "list" and model.emit[m["type"]]["name"] in active]
        children = [m for m in info["members"] if m["kind"] == "children"]
        w("procedure %s(A: %s; var S: TLandrixGaebString);" % (oth_proc(info), name))
        labelled = [m for m in info["members"] if m["kind"] in ("object", "list")
                    and m["schema"] not in TEXT_LAYOUT and model.emit[m["type"]]["name"] in active]
        if lists or children or labelled:
            w("var")
            if lists or children:
                w("  I: Integer;")
            if labelled:
                w("  L: Integer;")
        w("begin")
        for a in attrs(info):
            if a["vtype"] == "TLandrixGaebString":
                w("  if A.%s <> '' then" % a["name"])
                w("    S := S + #5 + '@%s' + #6 + A.%s;" % (a["schema"], a["name"]))
            else:
                w("  if A.%s.HasValue then" % a["name"])
                w("    S := S + #5 + '@%s' + #6 + LandrixXmlUtf8ToWide(A.%s.Text);" % (a["schema"], a["name"]))
        for m in info["members"]:
            k = m["kind"]
            label = m.get("schema") or "#text"
            if k == "value":
                if name == span:
                    continue
                if m["vtype"] == "TLandrixXmlUtf8":
                    w("  if A.%s <> '' then" % m["name"])
                    w("    S := S + #5 + '%s' + #6 + LandrixXmlUtf8ToWide(A.%s);" % (label, m["name"]))
                elif m["vtype"] == "TLandrixGaebString":
                    w("  if A.%s <> '' then" % m["name"])
                    w("    S := S + #5 + '%s' + #6 + A.%s;" % (label, m["name"]))
                else:
                    w("  if A.%s.HasValue then" % m["name"])
                    w("    S := S + #5 + '%s' + #6 + LandrixXmlUtf8ToWide(A.%s.Text);" % (label, m["name"]))
            elif k == "base64":
                w("  if A.Base64 <> '' then")
                w("    S := S + #5 + '#base64' + #6 + LandrixXmlUtf8ToWide(A.Base64);")
            elif k == "object" and m["schema"] in TEXT_LAYOUT:
                if model.emit[m["type"]]["name"] not in active:
                    continue
                w("  if A.Has%s then" % m["name"])
                w("    %s(A.%s, S);" % (oth_proc(model.emit[m["type"]]), m["name"]))
            elif k == "object":
                if model.emit[m["type"]]["name"] not in active:
                    continue
                w("  if A.Has%s then" % m["name"])
                w("  begin")
                w("    L := Length(S);")
                w("    S := S + #11 + '%s';" % m["schema"])
                w("    %s(A.%s, S);" % (oth_proc(model.emit[m["type"]]), m["name"]))
                w("    if Length(S) = L + %d then" % (1 + len(m["schema"])))
                w("      SetLength(S, L);")
                w("  end;")
            elif k == "list" and m["schema"] in TEXT_LAYOUT:
                if model.emit[m["type"]]["name"] not in active:
                    continue
                w("  if A.Has%s then" % m["name"])
                w("    for I := 0 to Integer(A.%s.Count) - 1 do" % m["name"])
                w("      %s(A.%s[I], S);" % (oth_proc(model.emit[m["type"]]), m["name"]))
            elif k == "list":
                if model.emit[m["type"]]["name"] not in active:
                    continue
                w("  if A.Has%s then" % m["name"])
                w("    for I := 0 to Integer(A.%s.Count) - 1 do" % m["name"])
                lbl = m["name"] if m["schema"] == "#group" else m["schema"]
                w("    begin")
                w("      L := Length(S);")
                w("      S := S + #11 + '%s';" % lbl)
                w("      %s(A.%s[I], S);" % (oth_proc(model.emit[m["type"]]), m["name"]))
                w("      if Length(S) = L + %d then" % (1 + len(lbl)))
                w("        SetLength(S, L);")
                w("    end;")
            elif k == "children":
                w("  if A.HasChildren then")
                w("    for I := 0 to Integer(A.Children.Count) - 1 do")
                w("      OthNode(A.Children[I], S);")
        w("end;")
        w("")


def gen_compare(model):
    """Test unit: field by field comparison of two syntax models (plan,
    phase 1 step 10). Reports paths only, never values."""
    out = []
    w = out.append
    w(HEADER.replace("{ GENERATED by", "{ GENERATED by", 1).rstrip("\n"))
    w("""
{ Comparison of two syntax models for the round trip tests (read - write -
  read). Test only: no public compare API before the API freeze. Decimals
  compare by value (the writer normalises the scale); every difference is
  one line with the element path, never a value, so the comparison can run
  on real files. }

unit LandrixGaebTestXmlCompare;

{$I LandrixGaeb.inc}

interface

uses
  Classes,
  LandrixGaebTypes,
  LandrixGaebXmlBase,
  LandrixGaebXmlModel;

{ Adds one line per difference between A and B to ADiffs (empty if equal). }
procedure CompareGaebModels(A, B: TLandrixGaebXmlGAEB; ADiffs: TStrings);

{ As CompareGaebModels, but skips the text nodes of A (text the reader kept
  in element-only content, which the writer leaves out) and counts them in
  ASkipped; everything else is compared as strictly. }
procedure CompareGaebModelsSkipText(A, B: TLandrixGaebXmlGAEB; ADiffs: TStrings; out ASkipped: Integer);

{ As CompareGaebModels for the acceptance of a reader of another format:
  attributes ID and IDRef are not compared (IDs are generated), and text
  containers (DetailTxt, OutlTxt, LblTx, p, ...) are compared by their
  plain text (as LandrixGaebPlainText, with number, kind, caption, body and
  tail of each complement, not its mark Empty; spaces at line ends and
  empty lines ignored) and by what they hold besides it (values, pictures,
  attachments),
  not by their structure: formatting is a documented loss. }
procedure CompareGaebModelsAccept(A, B: TLandrixGaebXmlGAEB; ADiffs: TStrings);

{ The plain text CompareGaebModelsAccept compares for a text container. }
function CompareAcceptText(ANode: TLandrixGaebXmlNode): TLandrixGaebString;

{ The same three comparisons for a quantity determination (X31). }
procedure CompareGaebModelsQD(A, B: TLandrixGaebXmlGAEBQD; ADiffs: TStrings);
procedure CompareGaebModelsQDSkipText(A, B: TLandrixGaebXmlGAEBQD; ADiffs: TStrings; out ASkipped: Integer);
procedure CompareGaebModelsQDAccept(A, B: TLandrixGaebXmlGAEBQD; ADiffs: TStrings);

implementation

uses
  SysUtils,
  LandrixXmlBase,
  LandrixGaebBoQ;

var
  SkipText: Boolean;
  Skipped: Integer;
  { acceptance mode (CompareGaebModelsAccept) }
  Accept: Boolean;

function AcceptText(ANode: TLandrixGaebXmlNode): TLandrixGaebString; forward;
procedure OthNode(ANode: TLandrixGaebXmlNode; var S: TLandrixGaebString); forward;

{ What a text container holds besides its plain text (values, pictures,
  attachments; not attributes, which are formatting), in document order. }
function OtherContent(ANode: TLandrixGaebXmlNode): TLandrixGaebString;
begin
  Result := '';
  OthNode(ANode, Result);
end;

type
  { Plain text for the acceptance: as LandrixGaebPlainText, but a
    complement with its number, kind, caption, body and tail (not the
    mark Empty). }
  TAcceptText = class(TLandrixGaebTextVisitor)
  public
    Text: TLandrixGaebString;
    procedure Visit(const AEvent: TLandrixGaebTextEvent); override;
  end;

procedure TAcceptText.Visit(const AEvent: TLandrixGaebTextEvent);
var
  C: TLandrixGaebXmlTextComplement;
begin
  case AEvent.Kind of
    gteText:
      Text := Text + AEvent.Text;
    gteBeginParagraph, gteEndParagraph, gteBeginListItem, gteEndListItem, gteBeginRow, gteEndRow,
    gteLineBreak:
      Text := Text + #10;
    gteBeginCell:
      Text := Text + #9;
    gteImage:
      Text := Text + #4;
    gteComplement:
      begin
        C := TLandrixGaebXmlTextComplement(AEvent.Node);
        { Empty is not compared: the body is (a reader may mark an empty
          field, another program may not) }
        { control characters as separators: XML text cannot hold them }
        Text := Text + #1 + C.MarkLbl + #2 + C.Kind + #2;
        if C.HasComplCaption then
          Text := Text + AcceptText(C.ComplCaption);
        Text := Text + #2;
        if C.HasComplBody then
          Text := Text + AcceptText(C.ComplBody);
        Text := Text + #2;
        if C.HasComplTail then
          Text := Text + AcceptText(C.ComplTail);
        Text := Text + #3;
      end;
  else
    ;
  end;
end;

{ Plain text of a text container with the spaces at line ends and the
  empty lines removed: line breaks and paragraphs are the same, empty
  lines are layout. }
function AcceptText(ANode: TLandrixGaebXmlNode): TLandrixGaebString;
var
  R: TAcceptText;
  S: TLandrixGaebString;
  I: Integer;
begin
  R := TAcceptText.Create;
  try
    LandrixGaebVisitText(ANode, R);
    S := R.Text;
  finally
    R.Free;
  end;
  Result := '';
  for I := 1 to Length(S) do
    if S[I] = #10 then
    begin
      while (Result <> '') and ((Result[Length(Result)] = ' ') or (Result[Length(Result)] = #9)) do
        SetLength(Result, Length(Result) - 1);
      if (Result <> '') and (Result[Length(Result)] <> #10) then
        Result := Result + #10;
    end
    else
      Result := Result + S[I];
  while (Result <> '') and ((Result[Length(Result)] = ' ') or (Result[Length(Result)] = #9) or
    (Result[Length(Result)] = #10)) do
    SetLength(Result, Length(Result) - 1);
end;

procedure CmpNode(const P: string; A, B: TLandrixGaebXmlNode; D: TStrings); forward;
""")
    infos = [model.emit[n] for n in sorted(model.emit)]
    for info in infos:
        w("procedure %s(const P: string; A, B: %s; D: TStrings); forward;" % (cmp_proc(info), info["name"]))
    w("""
procedure CmpChildren(const P: string; A, B: TLandrixGaebXmlNodeList; D: TStrings);
var
  I, J: Integer;
  Q: string;
begin
  { I runs over A, J over B; with SkipText the text nodes of A have no
    counterpart in B }
  I := 0;
  J := 0;
  while (I < Integer(A.Count)) and (J < Integer(B.Count)) do
  begin
    if SkipText and (A[I] is TLandrixGaebXmlTextNode) then
    begin
      Inc(Skipped);
      Inc(I);
      Continue;
    end;
    Q := P + '/' + LandrixXmlUtf8ToString(A[I].ElementName) + '[' + IntToStr(I + 1) + ']';
    if (A[I].ClassType <> B[J].ClassType) or (A[I].ElementName <> B[J].ElementName) then
      D.Add(Q + ' (kind of child)')
    else
      CmpNode(Q, A[I], B[J], D);
    Inc(I);
    Inc(J);
  end;
  while SkipText and (I < Integer(A.Count)) and (A[I] is TLandrixGaebXmlTextNode) do
  begin
    Inc(Skipped);
    Inc(I);
  end;
  if (I < Integer(A.Count)) or (J < Integer(B.Count)) then
    D.Add(P + ' (number of children)');
end;

{ With SkipText: True if AList holds text nodes only (counted as skipped). }
function OnlySkippedText(AList: TLandrixGaebXmlNodeList): Boolean;
var
  I: Integer;
begin
  Result := SkipText;
  for I := 0 to Integer(AList.Count) - 1 do
    if not (AList[I] is TLandrixGaebXmlTextNode) then
      Result := False;
  if Result then
    Inc(Skipped, Integer(AList.Count));
end;

procedure CmpNode(const P: string; A, B: TLandrixGaebXmlNode; D: TStrings);
begin
  if A.IsPresent <> B.IsPresent then
    D.Add(P + ' (presence)');
  if A is TLandrixGaebXmlValueNode then
  begin
    if TLandrixGaebXmlValueNode(A).Value <> TLandrixGaebXmlValueNode(B).Value then
      D.Add(P);
  end
  else if A is TLandrixGaebXmlTextNode then
  begin
    if TLandrixGaebXmlTextNode(A).Text <> TLandrixGaebXmlTextNode(B).Text then
      D.Add(P + ' (text)');
  end""")
    for info in infos:
        w("  else if A is %s then" % info["name"])
        w("    %s(P, %s(A), %s(B), D)" % (cmp_proc(info), info["name"], info["name"]))
    w("""  else
    D.Add(P + ' (unknown node class)');
end;
""")
    gen_other(w, infos, model)
    for info in infos:
        name = info["name"]
        w("procedure %s(const P: string; A, B: %s; D: TStrings);" % (cmp_proc(info), name))
        lists = [m for m in info["members"] if m["kind"] == "list"]
        if lists:
            w("var")
            w("  I, N: Integer;")
        w("begin")
        w("  if A.IsPresent <> B.IsPresent then")
        w("    D.Add(P + ' (presence)');")
        if is_text_container(info):
            w("  if Accept then")
            w("  begin")
            w("    if AcceptText(A) <> AcceptText(B) then")
            w("      D.Add(P + ' (plain text)');")
            w("    if OtherContent(A) <> OtherContent(B) then")
            w("      D.Add(P + ' (other content)');")
            w("    Exit;")
            w("  end;")
        for a in info["attributes"]:
            ref = a["schema"] in ("ID", "IDRef")
            if a["vtype"] == "TLandrixGaebString":
                w("  if %sA.%s <> B.%s%s then" % ("not Accept and (" if ref else "", a["name"], a["name"],
                                                ")" if ref else ""))
            else:
                w("  if %snot A.%s.Equals(B.%s) then" % ("not Accept and " if ref else "", a["name"], a["name"]))
            w("    D.Add(P + '/@%s');" % a["schema"])
            w("  if A.IsMarkedEmpty('@%s') <> B.IsMarkedEmpty('@%s') then" % (a["schema"], a["schema"]))
            w("    D.Add(P + '/@%s (empty mark)');" % a["schema"])
        for m in info["members"]:
            k = m["kind"]
            label = m.get("schema") or "#text"
            if k == "value":
                if m["vtype"] in ("TLandrixGaebString", "TLandrixXmlUtf8"):
                    w("  if A.%s <> B.%s then" % (m["name"], m["name"]))
                else:
                    w("  if not A.%s.Equals(B.%s) then" % (m["name"], m["name"]))
                w("    D.Add(P + '/%s');" % label)
                if m["schema"]:
                    w("  if A.IsMarkedEmpty('%s') <> B.IsMarkedEmpty('%s') then" % (m["schema"], m["schema"]))
                    w("    D.Add(P + '/%s (empty mark)');" % m["schema"])
            elif k == "base64":
                w("  if A.Base64 <> B.Base64 then")
                w("    D.Add(P + '/#base64');")
            elif k == "object":
                w("  if A.Has%s <> B.Has%s then" % (m["name"], m["name"]))
                w("    D.Add(P + '/%s (presence)')" % m["schema"])
                w("  else if A.Has%s then" % m["name"])
                w("    %s(P + '/%s', A.%s, B.%s, D);" % (cmp_proc(model.emit[m["type"]]), m["schema"],
                                                       m["name"], m["name"]))
            elif k == "list":
                label = m["name"] if m["schema"] == "#group" else m["schema"]
                w("  if A.Has%s <> B.Has%s then" % (m["name"], m["name"]))
                w("    D.Add(P + '/%s (presence)')" % label)
                w("  else if A.Has%s then" % m["name"])
                w("  begin")
                w("    if A.%s.Count <> B.%s.Count then" % (m["name"], m["name"]))
                w("      D.Add(P + '/%s (count)');" % label)
                w("    N := Integer(A.%s.Count);" % m["name"])
                w("    if Integer(B.%s.Count) < N then" % m["name"])
                w("      N := Integer(B.%s.Count);" % m["name"])
                w("    for I := 0 to N - 1 do")
                w("      %s(P + '/%s[' + IntToStr(I + 1) + ']', A.%s[I], B.%s[I], D);" % (
                    cmp_proc(model.emit[m["type"]]), label, m["name"], m["name"]))
                w("  end;")
            elif k == "children":
                w("  if A.HasChildren and B.HasChildren then")
                w("    CmpChildren(P, A.Children, B.Children, D)")
                w("  else if B.HasChildren or (A.HasChildren and not OnlySkippedText(A.Children)) then")
                w("    D.Add(P + ' (children present)');")
        w("end;")
        w("")
    for root_type in model.roots:
        root = model.emit[root_type]
        sfx = ROOT_SUFFIX[root_type]
        w("procedure CompareGaebModels%s(A, B: %s; ADiffs: TStrings);" % (sfx, root["name"]))
        w("begin")
        w("  SkipText := False;")
        w("  %s('/GAEB', A, B, ADiffs);" % cmp_proc(root))
        w("end;")
        w("")
        if root_type == model.roots[0]:
            w("function CompareAcceptText(ANode: TLandrixGaebXmlNode): TLandrixGaebString;")
            w("begin")
            w("  Result := AcceptText(ANode);")
            w("end;")
            w("")
        w("procedure CompareGaebModels%sAccept(A, B: %s; ADiffs: TStrings);" % (sfx, root["name"]))
        w("begin")
        w("  SkipText := False;")
        w("  Accept := True;")
        w("  try")
        w("    %s('/GAEB', A, B, ADiffs);" % cmp_proc(root))
        w("  finally")
        w("    Accept := False;")
        w("  end;")
        w("end;")
        w("")
        w("procedure CompareGaebModels%sSkipText(A, B: %s; ADiffs: TStrings; out ASkipped: Integer);" % (sfx, root["name"]))
        w("begin")
        w("  SkipText := True;")
        w("  Skipped := 0;")
        w("  try")
        w("    %s('/GAEB', A, B, ADiffs);" % cmp_proc(root))
        w("  finally")
        w("    SkipText := False;")
        w("  end;")
        w("  ASkipped := Skipped;")
        w("end;")
        w("")
    w("end.")
    return "\r\n".join("\n".join(out).split("\n")) + "\r\n"


def main(argv):
    args = argv[1:]
    if len(args) > 1 or any(a not in ("--check", "--update-names") for a in args):
        fail("usage: gen-gaeb-model.py [--check | --update-names]")
    if not os.path.exists(MERGED):
        fail("%s missing, run extract-gaeb-xsd.py and merge-gaeb.py first" % MERGED)
    merged = json.load(io.open(MERGED, encoding="utf-8"))
    data = json.load(io.open(NAMES, encoding="utf-8")) if os.path.exists(NAMES) else {}
    names = Names(data, "--update-names" in args)
    model = Model(merged, names)
    model.build()
    names.prune()
    if names.missing:
        for m in names.missing[:40]:
            sys.stderr.write("  " + m + "\n")
        fail("%d name(s) missing or unused in names.json; run with --update-names and review the diff"
             % len(names.missing))
    if "--update-names" in args:
        text = json.dumps(names.data, indent=1, ensure_ascii=True, sort_keys=True) + "\n"
        io.open(NAMES, "w", encoding="utf-8", newline="\n").write(text)
        print("gen-gaeb-model: names.json updated")
    prof = Profiles(model)
    prof.build()
    units = [(MODEL_UNIT, gen_model(model)), (CODES_UNIT, gen_codes(model)),
             (READER_UNIT, gen_reader(model)), (PROFILES_UNIT, gen_profiles(model, prof)),
             (WRITER_UNIT, gen_writer(model, prof))]
    grammar = Grammar(prof.contexts)
    grammar.build()
    units.append((GRAMMAR_UNIT, gen_grammar(grammar)))
    units.append((COMPARE_UNIT, gen_compare(model)))
    for path, text in units:
        if any(ord(ch) > 127 for ch in text):
            fail("%s: non-ASCII output" % path)
    if "--check" in args:
        status = 0
        for path, text in units:
            current = io.open(path, "rb").read() if os.path.exists(path) else None
            if current != text.encode("ascii"):
                sys.stderr.write("gen-gaeb-model: %s is not up to date\n" % os.path.basename(path))
                status = 1
        if status == 0:
            print("gen-gaeb-model: units up to date")
        # the stable generated units only grow (tools/check-api.py)
        api = subprocess.call([sys.executable, os.path.join(ROOT, "tools", "check-api.py"), "--units",
                               "LandrixGaebXmlModel,LandrixGaebXmlReader,LandrixGaebXmlWriter"])
        return status or api
    for path, text in units:
        io.open(path, "wb").write(text.encode("ascii"))
        print("gen-gaeb-model: wrote %s (%d lines)" % (os.path.basename(path), text.count("\r\n")))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
