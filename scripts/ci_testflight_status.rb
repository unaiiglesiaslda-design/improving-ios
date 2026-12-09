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
  "/v1/builds?filter[app]=#{app_id}&sort=-uploadedDate&limit=4&include=preReleaseVersion,buildBetaDetail",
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
deep_rows = []
latest_build = builds.first

builds.each do |b|
  b_id = b["id"]
  attrs = b["attributes"] || {}
  ver = attrs["version"] || "?"
  pre_id = b.dig("relationships", "preReleaseVersion", "data", "id")
  mkt = pre_versions[pre_id] || "?"
  aud = attrs["buildAudienceType"] || "nil"
  min_os = attrs["minOsVersion"] || "?"
  proc_st = attrs["processingState"] || "?"

  # Direct endpoint query for buildBetaDetail!
  direct_det = asc_request("GET", "/v1/builds/#{b_id}/buildBetaDetail", jwt, nil, allow_fail: true)
  det_summary = if direct_det["_error_status"]
    "direct_err=#{direct_det['_error_status']}(#{direct_det['_error_detail']})"
  elsif direct_det["data"].nil?
    "direct_data=nil"
  else
    da = direct_det.dig("data", "attributes") || {}
    "int=#{da['internalBuildState'] || '?'} ext=#{da['externalBuildState'] || '?'} auto=#{da['autoNotifyEnabled']}"
  end

  deep_rows << "v#{mkt}(b#{ver}) proc=#{proc_st} aud=#{aud} minOS=#{min_os} #{det_summary}"
end

puts "::notice title=TestFlight Deep::#{deep_rows.join(' || ')}"

# Inspect internal beta group builds & testers count
groups_resp = asc_request("GET", "/v1/apps/#{app_id}/betaGroups?limit=20", jwt, nil, allow_fail: true)
groups = groups_resp["data"] || []
group_rows = []
internal_groups = groups.select { |g| g.dig("attributes", "isInternalGroup") == true }

internal_groups.each_with_index do |g, idx|
  gid = g["id"]
  ga = g["attributes"] || {}
  gb_resp = asc_request("GET", "/v1/betaGroups/#{gid}/builds?limit=6", jwt, nil, allow_fail: true)
  gb_vers = (gb_resp["data"] || []).map { |x| "b#{x.dig('attributes', 'version')}" }.join(",")
  gt_resp = asc_request("GET", "/v1/betaGroups/#{gid}/betaTesters?limit=20", jwt, nil, allow_fail: true)
  gt_count = (gt_resp["data"] || []).length
  group_rows << "grp#{idx}:allBuilds=#{ga['hasAccessToAllBuilds']} testers=#{gt_count} builds=[#{gb_vers}]"
end
puts "::notice title=TestFlight GroupBuilds::#{group_rows.empty? ? 'none' : group_rows.join(' || ')}"

# Try explicit notification + check what Apple returns for latest build
actions = []
if latest_build
  b_id = latest_build["id"]
  b_ver = latest_build.dig("attributes", "version") || "?"

  # Check direct buildBetaDetail id
  direct_det = asc_request("GET", "/v1/builds/#{b_id}/buildBetaDetail", jwt, nil, allow_fail: true)
  det_id = direct_det.dig("data", "id")
  if det_id
    da = direct_det.dig("data", "attributes") || {}
    if da["autoNotifyEnabled"] == false
      pr = asc_request(
        "PATCH",
        "/v1/buildBetaDetails/#{det_id}",
        jwt,
        { data: { type: "buildBetaDetails", id: det_id, attributes: { autoNotifyEnabled: true } } },
        allow_fail: true
      )
      actions << (pr["_error_status"] ? "patch_auto_err=#{pr['_error_status']}" : "enabled_autoNotify")
    end
  end

  # Trigger TestFlight notification for latest build (if already ready, pushes immediately; if blocked, reveals exact Apple reason!)
  notif_resp = asc_request(
    "POST",
    "/v1/buildBetaNotifications",
    jwt,
    {
      data: {
        type: "buildBetaNotifications",
        relationships: {
          build: { data: { type: "builds", id: b_id } },
        },
      },
    },
    allow_fail: true
  )
  if notif_resp["_error_status"]
    actions << "notify_b#{b_ver}_err=#{notif_resp['_error_status']}:#{notif_resp['_error_detail']}"
  else
    actions << "notify_b#{b_ver}_SENT_OK"
  end

  # Also check latest build betaAppReviewSubmission or processing diagnostics via buildBundles
  bundles_resp = asc_request("GET", "/v1/builds/#{b_id}/buildBundles?limit=5", jwt, nil, allow_fail: true)
  if bundles_resp["_error_status"]
    actions << "bundles_err=#{bundles_resp['_error_status']}"
  else
    btypes = (bundles_resp["data"] || []).map { |x| "#{x.dig('attributes', 'bundleType')}:#{x.dig('attributes', 'platformBuild')}" }.join(",")
    actions << "bundles=[#{btypes}]"
  end
end

puts "::notice title=TestFlight Action::#{actions.join(' || ')}"
