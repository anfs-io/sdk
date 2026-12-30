# frozen_string_literal: true

# A schema of another source's tool, ctm (rws's: report 82a2ab9a), for the generator's tests: an
# instance found by its tenant and its name (show <tenant> <name>), made with params no row has
# (image, size); a lease with no show, found by its list, removed by its name
module CtmSchema
  module_function

  def param(name, role, arg: nil, sensitive: false)
    schema = { "type" => %w[string null] }
    schema["x-anfs-arg"] = arg if arg
    { "name" => name, "required" => false, "schema" => schema, "x-anfs-param" => role,
      "x-anfs-sensitive" => (true if sensitive) }.compact
  end

  def rows(*fields)
    row = { "type" => "object", "properties" => fields.to_h { [it, { "type" => %w[string null] }] } }
    { "schema" => { "anyOf" => [{ "type" => "array", "items" => row }, { "$ref" => "#/components/schemas/Page" }] } }
  end

  def object(*fields)
    { "schema" => { "type" => "object", "properties" => fields.to_h { [it, { "type" => %w[string null] }] } } }
  end

  def method(name, params, result = nil, grant: "read")
    { "name" => name, "summary" => name, "params" => params, "result" => result, "x-anfs-grant" => grant,
      "x-anfs-tool" => "ctm" }.compact
  end

  def doc
    { "openrpc" => "1.3.2", "info" => { "title" => "ctm", "version" => "0.52.0" },
      "components" => { "schemas" => { "Page" => { "type" => "object" } } },
      "methods" => [
        method("ctm.instance.list", [param("tenant", "filter"), param("name", "filter"), param("sort", "value")],
               rows("tenant", "name", "status")),
        method("ctm.instance.show", [param("tenant", "arg", arg: "tenant"), param("name", "arg", arg: "name")],
               object("tenant", "name", "status", "image")),
        method("ctm.instance.create", [param("tenant", "arg", arg: "tenant"), param("name", "arg", arg: "name"),
                                       param("size", "value"), param("token", "value", sensitive: true),
                                       param("yes", "flag"), param("dry_run", "flag")], grant: "write"),
        method("ctm.instance.remove", [param("tenant", "arg", arg: "tenant"), param("name", "arg", arg: "name"),
                                       param("yes", "flag")], grant: "write"),
        method("ctm.lease.list", [param("tenant", "value"), param("lease", "filter")], rows("lease", "until")),
        method("ctm.lease.remove",
               [param("tenant", "value"), param("lease", "arg", arg: "lease"), param("yes", "flag")],
               grant: "write")
      ] }
  end
end
