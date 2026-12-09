#!/usr/bin/env ruby
# frozen_string_literal: true

require "base64"
require "json"
require "net/http"
require "openssl"
require "uri"

def die(msg)
  puts "::error title=TestFlight Check Error::#{msg}"
  exit 1
end

def b64url(data)
  Base64.urlsafe_encode64(data, padding: false)
end

def generate_jwt(key_id, issuer_id, p8_path)
  raw_key = File.read(p8_path)
  pkey = OpenSSL::PKey.read(raw_key)
  now = Time.now.to_i
  header = { alg: "ES256", kid: key_id, typ: "JWT" }
  payload = { iss: issuer_id, iat: now, exp: now + 900, aud: "appstoreconnect-v1" }
  signing_input = "#{b64url(header.to_json)}.#{b64url(payload.to_json)}"
  der_sig = pkey.sign("SHA256", signing_input)
  asn1 = OpenSSL::ASN1.decode(der_sig)
  r = asn1.value[0].value.to_s(2).rjust(32, "\x00")[-32, 32]
  s = asn1.value[1].value.to_s(2).rjust(32, "\x00")[-32, 32]
  "#{signing_input}.#{b64url(r + s)}"
end

def asc_request(method, path, jwt, body = nil, allow_fail: false)
  uri = URI("https://api.appstoreconnect.apple.com#{path}")
  http = Net::HTTP.new(uri.host, uri.port)
  http.use_ssl = true
  http.read_timeout = 30
  req_class = {
    "GET" => Net::HTTP::Get,
    "POST" => Net::HTTP::Post,
    "PATCH" => Net::HTTP::Patch,
    "DELETE" => Net::HTTP::Delete,
  }.fetch(method)
  req = req_class.new(uri.request_uri)
  req["Authorization"] = "Bearer #{jwt}"
  req["Content-Type"] = "application/json"
  req.body = body.to_json if body
  res = http.request(req)
  parsed = res.body && !res.body.empty? ? (JSON.parse(res.body) rescue {}) : {}
  unless res.is_a?(Net::HTTPSuccess)
    code = res.code.to_i
    err_detail = (parsed["errors"] || []).map { |e| "#{e['code']}:#{e['detail']}" }.join(" | ")
    if allow_fail
      return { "_error_status" => code, "_error_detail" => err_detail }
    end
    die("ASC API #{method} #{path} failed (#{code}): #{err_detail}")
  end
  parsed
end

key_id = ENV["ASC_KEY_ID"] || die("Missing ASC_KEY_ID")
issuer_id = ENV["ASC_ISSUER_ID"] || die("Missing ASC_ISSUER_ID")
p8_path = ENV["ASC_P8_PATH"] || die("Missing ASC_P8_PATH")
bundle_id = ENV["MAIN_BUNDLE_ID"] || "com.improving.health.ios"

jwt = generate_jwt(key_id, issuer_id, p8_path)

apps_resp = asc_request("GET", "/v1/apps?filter[bundleId]=#{URI.encode_www_form_component(bundle_id)}&limit=1", jwt)
app_id = apps_resp.dig("data", 0, "id") || die("App not found for bundleId #{bundle_id}")

builds_resp = asc_request(
  "GET",
  "/v1/builds?filter[app]=#{app_id}&sort=-uploadedDate&limit=5&include=preReleaseVersion,buildBetaDetail",
  jwt
)

included = builds_resp["included"] || []
pre_versions = {}
beta_details = {}
included.each do |inc|
  case inc["type"]
  when "preReleaseVersions"
    pre_versions[inc["id"]] = inc.dig("attributes", "version")
  when "buildBetaDetails"
    beta_details[inc["id"]] = inc["attributes"] || {}
  end
end

builds = builds_resp["data"] || []
summaries = []
latest_build = builds.first

builds.each do |b|
  attrs = b["attributes"] || {}
  pre_id = b.dig("relationships", "preReleaseVersion", "data", "id")
  det_id = b.dig("relationships", "buildBetaDetail", "data", "id")
  mkt = pre_versions[pre_id] || "?"
  det = beta_details[det_id] || {}
  ver = attrs["version"] || "?"
  proc_st = attrs["processingState"] || "?"
  enc = attrs.key?("usesNonExemptEncryption") ? (attrs["usesNonExemptEncryption"].nil? ? "nil" : attrs["usesNonExemptEncryption"].to_s) : "missing"
  int_st = det["internalBuildState"] || "?"
  ext_st = det["externalBuildState"] || "?"
  auto_n = det.key?("autoNotifyEnabled") ? det["autoNotifyEnabled"].to_s : "?"
  exp = attrs["expired"].to_s
  up = (attrs["uploadedDate"] || "?")[0, 19]
  summaries << "v#{mkt}(b#{ver}) proc=#{proc_st} enc=#{enc} int=#{int_st} ext=#{ext_st} autoNotify=#{auto_n} exp=#{exp} up=#{up}"
end

puts "::notice title=TestFlight Builds::#{summaries.empty? ? 'NO_BUILDS_FOUND' : summaries.join(' || ')}"

# Check Beta Groups (non-PII summary only)
groups_resp = asc_request("GET", "/v1/apps/#{app_id}/betaGroups?limit=50", jwt, nil, allow_fail: true)
groups = groups_resp["data"] || []
internal_groups = groups.select { |g| g.dig("attributes", "isInternalGroup") == true }
external_groups = groups.select { |g| g.dig("attributes", "isInternalGroup") != true }
all_builds_internal = internal_groups.count { |g| g.dig("attributes", "hasAccessToAllBuilds") == true }

group_summary = "internal=#{internal_groups.length}(allBuilds=#{all_builds_internal}) external=#{external_groups.length}"
if groups_resp["_error_status"]
  group_summary += " err=#{groups_resp['_error_status']}"
end
puts "::notice title=TestFlight Groups::#{group_summary}"

# Attempt safe automatic fixes on latest build if VALID
fixes = []
if latest_build
  b_id = latest_build["id"]
  b_attrs = latest_build["attributes"] || {}
  b_ver = b_attrs["version"] || "?"
  b_proc = b_attrs["processingState"]
  det_id = latest_build.dig("relationships", "buildBetaDetail", "data", "id")
  det = beta_details[det_id] || {}

  if b_proc == "VALID"
    # 1. Clear missing export compliance if usesNonExemptEncryption is nil
    if b_attrs["usesNonExemptEncryption"].nil?
      r = asc_request(
        "PATCH",
        "/v1/builds/#{b_id}",
        jwt,
        {
          data: {
            type: "builds",
            id: b_id,
            attributes: { usesNonExemptEncryption: false },
          },
        },
        allow_fail: true
      )
      if r["_error_status"]
        fixes << "enc_patch_err=#{r['_error_status']}"
      else
        fixes << "cleared_missing_compliance_b#{b_ver}"
      end
    end

    # 2. Ensure autoNotifyEnabled is true
    if det_id && det["autoNotifyEnabled"] == false
      r = asc_request(
        "PATCH",
        "/v1/buildBetaDetails/#{det_id}",
        jwt,
        {
          data: {
            type: "buildBetaDetails",
            id: det_id,
            attributes: { autoNotifyEnabled: true },
          },
        },
        allow_fail: true
      )
      if r["_error_status"]
        fixes << "autonotify_err=#{r['_error_status']}"
      else
        fixes << "enabled_autoNotify_b#{b_ver}"
      end
    end

    # 3. Ensure build is attached to any internal group that does not auto-include all builds
    internal_groups.each_with_index do |g, idx|
      next if g.dig("attributes", "hasAccessToAllBuilds") == true
      gid = g["id"]
      r = asc_request(
        "POST",
        "/v1/betaGroups/#{gid}/relationships/builds",
        jwt,
        { data: [{ type: "builds", id: b_id }] },
        allow_fail: true
      )
      if r["_error_status"]
        fixes << "attach_internal_#{idx}_err=#{r['_error_status']}"
      else
        fixes << "attached_b#{b_ver}_to_internal_group_#{idx}"
      end
    end
  else
    fixes << "latest_b#{b_ver}_not_valid_yet(proc=#{b_proc})"
  end
else
  fixes << "no_builds_found"
end

puts "::notice title=TestFlight AutoFix::#{fixes.empty? ? 'none_needed' : fixes.join(' ; ')}"
