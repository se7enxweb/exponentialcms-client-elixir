#!/usr/bin/env python3
"""Generates the Elixir client from one of the kernel's contracts.

Reads schema/exponential-$CONTRACT.openapi.json (OpenAPI 3.1; CONTRACT=core|extended, default core) and writes lib/exponential_cms/models.ex (the schemas as
structs, with their decoders), lib/exponential_cms/api.ex (one function per operation) and lib/exponentialcms.ex (the
Erlang facade, the module `exponentialcms`). Never edit those files: change this generator and run
scripts/generate.sh, which also runs `mix format` on them.

A construct of the contract this generator does not know is an error, never a guess: when the kernel's contract
starts using one, CI fails here and the generator learns it in the same pull request.
"""
import json
import os
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
# CONTRACT=core|extended picks the document, as in scripts/sync-contract.sh (default core)
CONTRACT = os.environ.get("CONTRACT", "core")
if CONTRACT not in ("core", "extended"):
    print(f"FAIL CONTRACT={CONTRACT}: use core or extended", file=sys.stderr)
    sys.exit(1)
SCHEMA_FILE = f"exponential-{CONTRACT}.openapi.json"
SCHEMA = ROOT / "schema" / SCHEMA_FILE
SOURCE = ROOT / "schema" / "SOURCE.json"
# Prose and validation keywords: the types do not check them, the API does
DOC_KEYS = {"description", "format", "minimum", "maximum", "deprecated", "example", "examples", "title", "default",
            "pattern", "minLength", "maxLength", "minItems", "maxItems", "uniqueItems", "exclusiveMinimum",
            "exclusiveMaximum", "multipleOf"}
METHODS = ("get", "post", "put", "patch", "delete")
MODELS = "ExponentialCMS.Models"


def fail(message):
    print(f"FAIL {message}", file=sys.stderr)
    sys.exit(1)


def words(name):
    text = re.sub(r"[^A-Za-z0-9]+", " ", name)
    text = re.sub(r"([a-z0-9])([A-Z])", r"\1 \2", text)
    text = re.sub(r"([A-Z]+)([A-Z][a-z])", r"\1 \2", text)
    return [w.lower() for w in text.split()]


def pascal(name):
    return "".join(w[:1].upper() + w[1:] for w in words(name))


def snake(name):
    return "_".join(words(name))


def check_keys(schema, allowed, where):
    unknown = set(schema) - allowed - DOC_KEYS
    unknown = {k for k in unknown if not k.startswith("x-")}
    if unknown:
        fail(f"{where}: the generator does not know {sorted(unknown)}")


class Contract:
    def __init__(self, document):
        self.document = document
        self.types = {}  # name -> ("struct", fields, description) | ("enum", values, description, open) | ("alias", ir, description)
        self.param_enums = set()
        components = document.get("components", {})
        self.schemas = components.get("schemas", {})
        self.parameters = components.get("parameters", {})
        for name, schema in self.schemas.items():
            self.component(name, schema)
        self.operations = [self.operation(path, method, op)
                           for path, item in document["paths"].items()
                           for method, op in item.items()]

    def register(self, name, entry):
        if name in self.types:
            fail(f"two types are named {name}")
        self.types[name] = entry

    def component(self, name, schema):
        if "allOf" in schema:
            check_keys(schema, {"allOf"}, name)
            parts = schema["allOf"]
            if len(parts) != 1 or set(parts[0]) != {"$ref"}:
                fail(f"{name}: allOf is supported with one $ref only")
            self.register(name, ("alias", ("ref", self.ref_name(parts[0]["$ref"])), schema.get("description")))
            return
        ir = self.parse(schema, name, open_enums=True)
        if ir != ("ref", name) and ir != ("enum", name):
            self.register(name, ("alias", ir, schema.get("description")))

    def ref_name(self, ref):
        prefix = "#/components/schemas/"
        if not ref.startswith(prefix) or ref[len(prefix):] not in self.schemas:
            fail(f"unknown $ref {ref}")
        return ref[len(prefix):]

    def parse(self, schema, hint, open_enums):
        """The type of a schema: ("int"), ("num"), ("bool"), ("str"), ("datetime"), ("ref", name), ("enum", name),
        ("list", ir), ("map"), ("any") (a JSON value as it is: a oneOf of several shapes, a list of several types),
        ("null", ir)."""
        if "$ref" in schema:
            check_keys(schema, {"$ref"}, hint)
            return ("ref", self.ref_name(schema["$ref"]))
        if "oneOf" in schema:
            check_keys(schema, {"oneOf"}, hint)
            options = schema["oneOf"]
            rest = [o for o in options if o != {"type": "null"}]
            if len(rest) == 1:
                return ("null", self.parse(rest[0], hint, open_enums))
            # several shapes: the JSON value as it is
            return ("null", ("any",)) if len(rest) < len(options) else ("any",)
        kind = schema.get("type")
        nullable = False
        if isinstance(kind, list):
            nullable = "null" in kind
            kinds = [k for k in kind if k != "null"]
            if len(kinds) != 1:
                # several types: the JSON value as it is
                return ("null", ("any",)) if nullable else ("any",)
            kind = kinds[0]
        if "enum" in schema:
            check_keys(schema, {"type", "enum"}, hint)
            if kind != "string":
                fail(f"{hint}: only string enums are supported")
            values = [v for v in schema["enum"] if v is not None]
            self.register(hint, ("enum", values, schema.get("description"), open_enums))
            if not open_enums:
                self.param_enums.add(hint)
            ir = ("enum", hint)
        elif kind == "integer":
            check_keys(schema, {"type"}, hint)
            ir = ("int",)
        elif kind == "number":
            check_keys(schema, {"type"}, hint)
            ir = ("num",)
        elif kind == "boolean":
            check_keys(schema, {"type"}, hint)
            ir = ("bool",)
        elif kind == "string":
            check_keys(schema, {"type"}, hint)
            ir = ("datetime",) if schema.get("format") == "date-time" else ("str",)
        elif kind == "array":
            check_keys(schema, {"type", "items"}, hint)
            ir = ("list", self.parse(schema["items"], hint + "Item", open_enums))
        elif kind == "object":
            check_keys(schema, {"type", "properties", "required", "additionalProperties"}, hint)
            if schema.get("properties"):
                # additionalProperties false, true or a schema: the struct has the named properties; more keys
                # (a map of typed values next to them) are not kept
                self.struct(hint, schema)
                ir = ("ref", hint)
            else:
                # no properties: a map, of any values (true, absent, false) or of typed values (a schema)
                extra = schema.get("additionalProperties", True)
                if not isinstance(extra, (bool, dict)):
                    fail(f"{hint}: additionalProperties {extra!r} is not supported")
                ir = ("map",)
        else:
            fail(f"{hint}: the type {kind!r} is not supported")
        return ("null", ir) if nullable else ir

    def struct(self, name, schema):
        required = set(schema.get("required", []))
        fields = []
        self.register(name, ("struct", fields, schema.get("description")))
        for prop, sub in schema["properties"].items():
            ir = self.parse(sub, name + pascal(prop), open_enums=True)
            fields.append({"wire": prop, "ir": ir, "required": prop in required,
                           "description": sub.get("description"), "deprecated": sub.get("deprecated", False)})
        unknown = required - set(schema["properties"])
        if unknown:
            fail(f"{name}: required names unknown properties {sorted(unknown)}")

    def parameter(self, param, op_name):
        component = None
        if "$ref" in param:
            prefix = "#/components/parameters/"
            ref = param["$ref"]
            if not ref.startswith(prefix) or ref[len(prefix):] not in self.parameters:
                fail(f"unknown parameter {ref}")
            component = ref[len(prefix):]
            param = self.parameters[component]
        check_keys(param, {"name", "in", "required", "schema", "style", "explode"}, f"{op_name} parameter")
        where = param["in"]
        if where not in ("path", "query", "header"):
            fail(f"{op_name}: parameters in {where} are not supported")
        hint = component if component else op_name + pascal(param["name"])
        if hint in self.types and self.types[hint][0] == "enum" and hint in self.param_enums:
            ir = ("enum", hint)
        else:
            ir = self.parse(param["schema"], hint, open_enums=False)
        if ir[0] == "list":
            # style form, explode false: the values comma separated
            if where != "query" or param.get("style", "form") != "form" or param.get("explode", True) is not False:
                fail(f"{op_name}: the list parameter {param['name']} is supported as style form, explode false only")
            if ir[1][0] not in ("int", "num", "bool", "str", "enum"):
                fail(f"{op_name}: the list parameter {param['name']} has items that are not supported")
        elif ir[0] in ("map", "null", "ref", "any"):
            fail(f"{op_name}: the parameter {param['name']} has a type that is not supported")
        return {"wire": param["name"], "in": where, "required": where == "path" or param.get("required", False),
                "ir": ir, "description": param.get("description")}

    def operation(self, path, method, op):
        if method not in METHODS:
            fail(f"{method.upper()} {path}: the method is not supported")
        check_keys(op, {"operationId", "tags", "summary", "parameters", "requestBody", "responses", "security"}, path)
        op_id = op.get("operationId") or fail(f"{path}: no operationId")
        params = [self.parameter(p, pascal(op_id)) for p in op.get("parameters", [])]
        body = None
        if "requestBody" in op:
            request = op["requestBody"]
            check_keys(request, {"required", "content"}, f"{op_id} request body")
            if set(request.get("content", {})) != {"application/json"}:
                fail(f"{op_id}: the request body is supported as application/json only")
            body_ir = self.parse(request["content"]["application/json"]["schema"], pascal(op_id) + "Request",
                                 open_enums=True)
            if body_ir[0] not in ("ref", "map", "any"):
                fail(f"{op_id}: the request body is supported as an object only")
            body = {"ir": body_ir, "required": request.get("required", False),
                    "description": request.get("description")}
        ok = op["responses"].get("200") or fail(f"{op_id}: no 200 answer")
        content = ok.get("content", {}).get("application/json") or fail(f"{op_id}: the 200 answer is not JSON")
        result = self.parse(content["schema"], pascal(op_id) + "Result", open_enums=True)
        segments = []
        for segment in path.strip("/").split("/"):
            match = re.fullmatch(r"\{(.+)\}", segment)
            if match:
                found = [p for p in params if p["in"] == "path" and p["wire"] == match.group(1)]
                if len(found) != 1:
                    fail(f"{op_id}: the path parameter {segment} is not described")
                segments.append(("param", found[0]))
            else:
                segments.append(("literal", segment))
        return {"id": op_id, "method": method, "path": path, "summary": op.get("summary"),
                "description": op.get("description"), "params": params, "body": body, "result": result,
                "segments": segments}



# ---------------------------------------------------------------------------------------------------------------------
# Elixir


def text(value):
    """Prose of the contract inside an Elixir heredoc: no interpolation, no closing quotes."""
    value = (value or "").strip()
    value = value.replace("\\", "\\\\").replace("#{", "\\#{").replace('"""', '\\"\\"\\"')
    return value


def heredoc(attribute, body, indent="  "):
    lines = [f'{indent}{attribute} """']
    for line in body.splitlines():
        lines.append(f"{indent}{line}" if line.strip() else "")
    lines.append(f'{indent}"""')
    return lines


def atom(value):
    name = snake(value)
    if re.fullmatch(r"[a-z_][a-zA-Z0-9_]*[?!]?", name or ""):
        return ":" + name
    return ":" + json.dumps(value)


def module(name):
    return f"{MODELS}.{name}"


def spec_term(ir, short=module):
    """The decoder of a type, as ExponentialCMS.Decode reads it; short maps a schema name to its written name."""
    kind = ir[0]
    if kind == "int":
        return ":integer"
    if kind == "num":
        return ":number"
    if kind == "bool":
        return ":boolean"
    if kind == "str":
        return ":string"
    if kind == "datetime":
        return ":datetime"
    if kind == "map":
        return ":map"
    if kind == "any":
        return ":any"
    if kind == "ref":
        return f"{{:struct, {short(ir[1])}}}"
    if kind == "enum":
        return f"{{:enum, {short(ir[1])}}}"
    if kind == "list":
        return f"{{:list, {spec_term(ir[1], short)}}}"
    if kind == "null":
        return spec_term(ir[1], short)
    fail(f"no decoder for {ir}")


def type_term(ir, short):
    """The typespec of a type; short maps a schema name to the name it is written with (its alias)."""
    kind = ir[0]
    if kind == "int":
        return "integer()"
    if kind == "num":
        return "number()"
    if kind == "bool":
        return "boolean()"
    if kind == "str":
        return "String.t()"
    if kind == "datetime":
        return "DateTime.t()"
    if kind == "map":
        return "map()"
    if kind == "any":
        return "term()"
    if kind in ("ref", "enum"):
        return f"{short(ir[1])}.t()"
    if kind == "list":
        return f"[{type_term(ir[1], short)}]"
    if kind == "null":
        return f"{type_term(ir[1], short)} | nil"
    fail(f"no typespec for {ir}")


def refs(ir, found):
    if ir[0] in ("ref", "enum"):
        found.add(ir[1])
    elif ir[0] in ("list", "null"):
        refs(ir[1], found)
    return found


def alias_lines(names, own, more=()):
    """The alias lines of a module, sorted as credo wants them (without regard to case): the schemas it names (never
    its own) and more."""
    full = [module(name) for name in names if name != own] + list(more)
    return [f"  alias {name}" for name in sorted(full, key=lambda name: (name.lower(), name))]


def short_for(own, aliased):
    def short(name):
        if name == own:
            return "__MODULE__"
        return name if name in aliased else module(name)
    return short


def models(contract, source):
    out = [HEADER.format(**source), ""]
    for name, entry in contract.types.items():
        out.append(f"defmodule {module(name)} do")
        if entry[0] == "struct":
            _, fields, description = entry
            doc = [text(description or f"The `{name}` schema of the contract."), "", "## Fields", ""]
            for field in fields:
                line = f"  * `:{snake(field['wire'])}` (`{field['wire']}`)"
                prose = text(field["description"])
                extra = []
                if prose:
                    extra.append(prose)
                if "datetime" in repr(field["ir"]):
                    extra.append("A `DateTime` (the API writes RFC 3339 text).")
                if field["deprecated"]:
                    extra.append("Deprecated.")
                doc.append(line + (" - " + " ".join(extra) if extra else ""))
            out += heredoc("@moduledoc", "\n".join(doc))
            out.append("")
            used = set()
            for field in fields:
                refs(field["ir"], used)
            used.discard(name)
            out += alias_lines(used, name, ["ExponentialCMS.Decode"])
            out.append("")
            out.append("  defstruct [")
            out.append(",\n".join(f"    :{snake(f['wire'])}" for f in fields))
            out.append("  ]")
            out.append("")
            short = short_for(name, used)
            out.append("  @type t :: %__MODULE__{")
            types = []
            for field in fields:
                ir = field["ir"]
                if not field["required"] and ir[0] != "null":
                    ir = ("null", ir)
                types.append(f"          {snake(field['wire'])}: {type_term(ir, short)}")
            out.append(",\n".join(types))
            out.append("        }")
            out.append("")
            out.append("  @fields [")
            out.append(",\n".join(f"    {{:{snake(f['wire'])}, {json.dumps(f['wire'])}, {spec_term(f['ir'], short)}}}"
                                  for f in fields))
            out.append("  ]")
            out.append("")
            out.append('  @doc "Decodes the JSON object of the schema (a map with string keys, as the API writes it)."')
            out.append("  @spec decode(map()) :: t()")
            out.append("  def decode(map), do: Decode.object(__MODULE__, map, @fields)")
            out.append("")
            out.append("  @doc false")
            out.append("  @spec __fields__() :: [{atom(), String.t(), Decode.spec()}]")
            out.append("  def __fields__, do: @fields")
        elif entry[0] == "enum":
            _, values, description, is_open = entry
            doc = [text(description or f"The values of `{name}`."), ""]
            doc.append("| Atom | Value |")
            doc.append("|---|---|")
            for value in values:
                doc.append(f"| `{atom(value)}` | `{value}` |")
            if is_open:
                doc += ["", "A value this version of the client does not know stays a string."]
            else:
                doc += ["", "A parameter: give the atom, or the value as a string."]
            out += heredoc("@moduledoc", "\n".join(doc))
            out.append("")
            out.append("  @values %{")
            out.append(",\n".join(f"    {json.dumps(v)} => {atom(v)}" for v in values))
            out.append("  }")
            out.append("")
            members = [atom(v) for v in values] + (["String.t()"] if is_open else [])
            out.append(f"  @type t :: {' | '.join(members)}")
            out.append("")
            out.append('  @doc "The values the client knows, as atoms."')
            out.append("  @spec values() :: [atom()]")
            out.append("  def values, do: Map.values(@values)")
            out.append("")
            out.append('  @doc "Decodes a value as the API writes it: the atom, or the string when it is not known."')
            out.append("  @spec decode(String.t()) :: t() | String.t()")
            out.append("  def decode(value) when is_binary(value), do: Map.get(@values, value, value)")
            out.append("")
            out.append('  @doc "The value as the API writes it (an atom of `values/0`, or a string as it is)."')
            out.append("  @spec to_wire(t() | String.t()) :: String.t()")
            out.append("  def to_wire(value) when is_binary(value), do: value")
            out.append("")
            out.append("  def to_wire(value) when is_atom(value) do")
            out.append("    case Enum.find(@values, fn {_wire, known} -> known == value end) do")
            out.append("      {wire, _known} -> wire")
            out.append(f'      nil -> raise ArgumentError, "not a value of {name}: #{{inspect(value)}}"')
            out.append("    end")
            out.append("  end")
        else:
            _, ir, description = entry
            body = text(description or f"The `{name}` schema of the contract.")
            if ir[0] == "ref":
                body += f"\n\nThe same as `{module(ir[1])}`."
            out += heredoc("@moduledoc", body)
            out.append("")
            used = refs(ir, set())
            out += alias_lines(used, name, ["ExponentialCMS.Decode"])
            out.append("")
            short = short_for(name, used)
            out.append(f"  @type t :: {type_term(ir, short)}")
            out.append("")
            out.append('  @doc "Decodes the value of the schema, as the API writes it."')
            out.append("  @spec decode(term()) :: t()")
            out.append(f"  def decode(value), do: Decode.value({spec_term(ir, short)}, value)")
        out.append("end")
        out.append("")
    return "\n".join(out).rstrip() + "\n"


def param_type(ir, short):
    if ir[0] == "enum":
        return f"{short(ir[1])}.t() | String.t()"
    if ir[0] == "list":
        return f"[{param_type(ir[1], short)}]"
    return type_term(ir, short)


def body_type(ir, short):
    """The typespec of a request body: its struct, or a map with the names of the API."""
    if ir[0] == "ref":
        return f"{short(ir[1])}.t() | map()"
    return type_term(ir, short)


def verb(op):
    return op["method"].upper()


def body_arg(op):
    """Whether the request body is a positional argument (a required body) of the operation's functions."""
    return op["body"] is not None and op["body"]["required"]


def api(contract, source):
    used = set()
    for op in contract.operations:
        refs(op["result"], used)
        for p in op["params"]:
            refs(p["ir"], used)
        if op["body"]:
            refs(op["body"]["ir"], used)
    short = short_for(None, used)
    out = [HEADER.format(**source), "", "defmodule ExponentialCMS.API do"]
    doc = f"""The operations of the contract (schema `{source['schemaHash']}`): one function per operation.

Each function takes an `ExponentialCMS.Client`, the required parameters of the operation in the order of the
path, the request body when the operation requires one, and a keyword list of the optional ones (`:body` for an
optional request body). It gives `{{:ok, value}}` or `{{:error, %ExponentialCMS.Error{{}}}}`.

A request body is the struct of its schema (`ExponentialCMS.Models`; fields that are `nil` are not sent) or a map
with the names of the API (`%{{"newParentNodeId" => 2}}`), sent as `application/json`. A list parameter is sent comma
separated.
The `_with_meta` variant gives `{{:ok, %ExponentialCMS.Response{{}}}}`: the value with the headers of the answer
(ETag, schema hash, cache tags, request id).

Every function also takes these options:

  * `:headers` - more request headers, a list of `{{name, value}}`
  * `:req_options` - options for `Req` that this request adds to those of the client

The operations:

"""
    for op in contract.operations:
        doc += f"  * `{snake(op['id'])}` - `{verb(op)} {op['path']}`: {op['summary'] or op['id']}\n"
    out += heredoc("@moduledoc", text(doc))
    out.append("")
    out += alias_lines(used, None, ["ExponentialCMS.Client", "ExponentialCMS.Error", "ExponentialCMS.Request",
                                    "ExponentialCMS.Response"])
    out.append("")
    out.append(f'  @schema_hash {json.dumps(source["schemaHash"])}')
    out.append("")
    out.append('  @doc "The schema hash of the contract this client was generated from (`X-Exponential-Schema`)."')
    out.append("  @spec schema_hash() :: String.t()")
    out.append("  def schema_hash, do: @schema_hash")
    for op in contract.operations:
        fn = snake(op["id"])
        required = [p for p in op["params"] if p["required"]]
        path_names = [p["wire"] for kind, p in op["segments"] if kind == "param"]
        required.sort(key=lambda p: (p["in"] != "path", path_names.index(p["wire"]) if p["wire"] in path_names else 0))
        optional = [p for p in op["params"] if not p["required"]]
        wires = {p["wire"] for p in op["params"] if p["in"] == "query"}
        result = type_term(op["result"], short)
        out.append("")
        out.append(f"  @{fn} %{{")
        entries = [f"    id: {json.dumps(op['id'])}", f"    method: :{op['method']}"]
        path = []
        for kind, value in op["segments"]:
            if kind == "literal":
                path.append(json.dumps(value))
            else:
                path.append(str(required.index(value)))
        entries.append(f"    path: [{', '.join(path)}]")
        args = ", ".join(f"{{{json.dumps(p['wire'])}, :{p['in']}, {spec_term(p['ir'], short)}}}" for p in required)
        entries.append(f"    args: [{args}]")
        opts = ", ".join(f"{snake(p['wire'])}: {{{json.dumps(p['wire'])}, :{p['in']}, {spec_term(p['ir'], short)}}}"
                         for p in optional)
        entries.append(f"    options: [{opts}]")
        if op["body"]:
            entries.append(f"    body: {{{':required' if op['body']['required'] else ':optional'}, "
                           f"{spec_term(op['body']['ir'], short)}}}")
        else:
            entries.append("    body: nil")
        entries.append(f"    result: {spec_term(op['result'], short)}")
        entries.append(f"    accepts_language: {str('lang' in wires).lower()}")
        entries.append(f"    accepts_image_aliases: {str('imageAliases' in wires).lower()}")
        out.append(",\n".join(entries))
        out.append("  }")
        out.append("")
        body = [text(op["summary"] or op["id"]), "", f"`{verb(op)} {op['path']}` (`{op['id']}`)."]
        if op["description"]:
            body += ["", text(op["description"])]
        request = op["body"]
        if required or body_arg(op):
            body += ["", "## Parameters", ""]
            for p in required:
                body.append(f"  * `{snake(p['wire'])}` (`{p['wire']}`, {p['in']}) - {text(p['description'])}".rstrip(" -"))
            if body_arg(op):
                kind = f"`{module(request['ir'][1])}` or a map" if request["ir"][0] == "ref" else "a map"
                body.append(f"  * `body` - the request body (JSON): {kind}")
        if optional or (request and not request["required"]):
            body += ["", "## Options", ""]
            if request and not request["required"]:
                kind = f"`{module(request['ir'][1])}` or a map" if request["ir"][0] == "ref" else "a map"
                body.append(f"  * `:body` - the request body (JSON), when there is one: {kind}")
            for p in optional:
                line = f"  * `:{snake(p['wire'])}` (`{p['wire']}`, {p['in']}) - {text(p['description'])}".rstrip(" -")
                if p["ir"][0] == "enum":
                    line += f" One of `{module(p['ir'][1])}`."
                body.append(line)
        if "lang" in wires or "imageAliases" in wires:
            body += ["", "The client's `:language` and `:image_aliases` apply unless the options set their own."]
        if any(p["in"] == "header" and p["wire"] == "If-None-Match" for p in op["params"]):
            body += ["", "With `:if_none_match` an answer that did not change is "
                         "`{:error, %ExponentialCMS.Error{reason: :not_modified}}`."]
        out += heredoc("@doc", "\n".join(body))
        args_list = "".join(f", {snake(p['wire'])}" for p in required)
        params = args_list + (", body" if body_arg(op) else "")
        types = "".join(f", {param_type(p['ir'], short)}" for p in required)
        if body_arg(op):
            types += f", {body_type(request['ir'], short)}"
        arity = len(required) + (1 if body_arg(op) else 0)
        out.append(f"  @spec {fn}(Client.t(){types}, keyword()) :: {{:ok, {result}}} | {{:error, Error.t()}}")
        out.append(f"  def {fn}(%Client{{}} = client{params}, opts \\\\ []) do")
        out.append(f"    with {{:ok, response}} <- {fn}_with_meta(client{params}, opts) do")
        out.append("      {:ok, response.value}")
        out.append("    end")
        out.append("  end")
        out.append("")
        out.append(f'  @doc "Like `{fn}/{arity + 2}`, with the headers of the answer."')
        out.append(f"  @spec {fn}_with_meta(Client.t(){types}, keyword()) :: {{:ok, Response.t()}} | {{:error, Error.t()}}")
        out.append(f"  def {fn}_with_meta(%Client{{}} = client{params}, opts \\\\ []) do")
        if body_arg(op):
            out.append(f"    Request.run(client, @{fn}, [{args_list[2:]}], [{{:body, body}} | opts])")
        else:
            out.append(f"    Request.run(client, @{fn}, [{args_list[2:]}], opts)")
        out.append("  end")
    out.append("end")
    return "\n".join(out).rstrip() + "\n"


def erlang(contract, source):
    out = [HEADER.format(**source), "", "# credo:disable-for-this-file Credo.Check.Readability.ModuleNames",
           "defmodule :exponentialcms do"]
    doc = """The client from Erlang (and every BEAM language): the module `exponentialcms`.

The same operations as `ExponentialCMS.API`, with Erlang terms: options are a map or a proplist, text is a
binary (a charlist is taken too), and values are plain maps with atom keys (no structs; a date and time is
RFC 3339 text).

```erlang
{ok, Client} = exponentialcms:new(<<"https://www.example.com/api/content/v1">>, #{language => <<"eng-GB">>}),
{ok, Content} = exponentialcms:get_content(Client, 57),
io:format("~ts~n", [maps:get(name, Content)]),
{ok, Page, Meta} = exponentialcms:list_children_with_meta(Client, 2, #{limit => 10, sort => published}),
case exponentialcms:get_content(Client, 57, #{if_none_match => maps:get(etag, Meta)}) of
    {error, #{reason := not_modified}} -> unchanged;
    {ok, Fresh} -> Fresh
end.
```

An error is `{error, Map}`: the fields of `ExponentialCMS.Error` (`reason`, `status`, `problem`,
`retry_after` ...).
"""
    out += heredoc("@moduledoc", text(doc))
    out.append("")
    out.append("  alias ExponentialCMS.API")
    out.append("  alias ExponentialCMS.Erlang")
    out.append("")
    out.append('  @doc "A client for the base URL of the API (`.../api/content/v1`), with the options of `ExponentialCMS.Client.new/2`."')
    out.append("  @spec new(iodata()) :: {:ok, ExponentialCMS.Client.t()} | {:error, map()}")
    out.append("  def new(base_url), do: Erlang.new(base_url, %{})")
    out.append("")
    out.append('  @doc "A client for the base URL, with options (a map or a proplist)."')
    out.append("  @spec new(iodata(), map() | list()) :: {:ok, ExponentialCMS.Client.t()} | {:error, map()}")
    out.append("  def new(base_url, opts), do: Erlang.new(base_url, opts)")
    for op in contract.operations:
        fn = snake(op["id"])
        required = [p for p in op["params"] if p["required"]]
        names = [snake(p["wire"]) for p in required] + (["body"] if body_arg(op) else [])
        n = len(names)
        params = "".join(f", {name}" for name in names)
        args = "[client" + params + "]"
        term = "".join(", term()" for _ in names)
        for suffix, shape, kind in (("", "{:ok, term()} | {:error, map()}", "call_value"),
                                    ("_with_meta", "{:ok, term(), map()} | {:error, map()}", "call_with_meta")):
            name = fn + suffix
            out.append("")
            if suffix:
                out.append(f'  @doc "Like `{fn}/{n + 2}`, as `{{ok, Value, Meta}}`: the value with the headers of the answer."')
            else:
                out.append(f'  @doc "`ExponentialCMS.API.{fn}/{n + 2}` from Erlang: `{{ok, Value}}` or `{{error, Map}}`."')
            out.append(f"  @spec {name}(ExponentialCMS.Client.t(){term}) :: {shape}")
            out.append(f"  def {name}(client{params}), do: {name}(client{params}, %{{}})")
            out.append("")
            out.append(f'  @doc "`{name}/{n + 1}` with options (a map or a proplist)."')
            out.append(f"  @spec {name}(ExponentialCMS.Client.t(){term}, map() | list()) :: {shape}")
            out.append(f"  def {name}(client{params}, opts) do")
            out.append(f"    Erlang.{kind}(&API.{fn}_with_meta/{n + 2}, {args}, opts)")
            out.append("  end")
    out.append("end")
    return "\n".join(out).rstrip() + "\n"


HEADER = ("# Generated by scripts/generate.py from schema/" + SCHEMA_FILE + " (schema {schemaHash}).\n"
          "# Do not edit: change the generator and run scripts/generate.sh.")


def main():
    document = json.loads(SCHEMA.read_text())
    if not str(document.get("openapi", "")).startswith("3.1"):
        fail("the contract is not OpenAPI 3.1")
    source = json.loads(SOURCE.read_text())
    contract = Contract(document)
    (ROOT / "lib" / "exponential_cms" / "models.ex").write_text(models(contract, source))
    (ROOT / "lib" / "exponential_cms" / "api.ex").write_text(api(contract, source))
    (ROOT / "lib" / "exponentialcms.ex").write_text(erlang(contract, source))
    print(f"PASS {len(contract.types)} types, {len(contract.operations)} operations, schema {source['schemaHash']}")


if __name__ == "__main__":
    main()
