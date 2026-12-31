#!/usr/bin/env ruby
# frozen_string_literal: true

require "base64"
require "fileutils"
require "json"
require "net/http"
require "openssl"
require "uri"

def die(msg)
  warn "ERROR: #{msg}"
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

def asc_request(method, path, jwt, body = nil)
  uri = URI("https://api.appstoreconnect.apple.com#{path}")
  http = Net::HTTP.new(uri.host, uri.port)
  http.use_ssl = true
  http.verify_mode = OpenSSL::SSL::VERIFY_PEER
  http.min_version = OpenSSL::SSL::TLS1_2_VERSION
  http.open_timeout = 15
  http.read_timeout = 30
  req_class = {
    "GET" => Net::HTTP::Get,
    "POST" => Net::HTTP::Post,
    "DELETE" => Net::HTTP::Delete,
  }.fetch(method)
  req = req_class.new(uri.request_uri)
  req["Authorization"] = "Bearer #{jwt}"
  req["Content-Type"] = "application/json"
  req.body = body.to_json if body
  res = http.request(req)
  parsed = res.body && !res.body.empty? ? JSON.parse(res.body) : {}
  unless res.is_a?(Net::HTTPSuccess)
    if res.code.to_i == 403
      die("App Store Connect API devolvió 403 Forbidden en #{path}. Asegúrate de que tu API Key (.p8) tenga rol 'Admin' (no solo 'App Manager') para poder leer/crear Provisioning Profiles automáticamente. Detalle: #{res.body}")
    end
    die("App Store Connect API #{method} #{path} falló (#{res.code}): #{res.body}")
  end
  parsed
end

def norm_serial(s)
  s.to_s.strip.gsub(/[^0-9A-Fa-f]/, "").upcase.sub(/\A0+/, "")
end

key_id = ENV["ASC_KEY_ID"] || die("Falta ASC_KEY_ID")
issuer_id = ENV["ASC_ISSUER_ID"] || die("Falta ASC_ISSUER_ID")
p8_path = ENV["ASC_P8_PATH"] || die("Falta ASC_P8_PATH")
cert_serial_raw = ENV["DIST_CERT_SERIAL"] || die("Falta DIST_CERT_SERIAL")
main_bundle_id = ENV["MAIN_BUNDLE_ID"] || "com.improving.health.ios"
widgets_bundle_id = ENV["WIDGETS_BUNDLE_ID"] || "#{main_bundle_id}.widgets"
watch_bundle_id = ENV["WATCH_BUNDLE_ID"] || "#{main_bundle_id}.watchkitapp"
watch_widgets_bundle_id = ENV["WATCH_WIDGETS_BUNDLE_ID"] || "#{main_bundle_id}.watchkitapp.widgets"
app_group_id = ENV["APP_GROUP_ID"] || "group.com.improving.health.ios"
github_env = ENV["GITHUB_ENV"]

target_serial = norm_serial(cert_serial_raw)
puts ">> Buscando certificado Apple Distribution en App Store Connect (serial=#{target_serial})..."
jwt = generate_jwt(key_id, issuer_id, p8_path)

certs_resp = asc_request("GET", "/v1/certificates?filter[certificateType]=DISTRIBUTION,IOS_DISTRIBUTION&limit=50", jwt)
certs = certs_resp["data"] || []
matched_cert = certs.find { |c| norm_serial(c.dig("attributes", "serialNumber")) == target_serial }
unless matched_cert
  available = certs.map { |c| "#{c['id']}:#{c.dig('attributes', 'certificateType')}:#{c.dig('attributes', 'serialNumber')}" }.join(", ")
  die("No se encontró el certificado con serial #{target_serial} en tu cuenta Developer. Certificados encontrados: [#{available}]")
end
cert_id = matched_cert["id"]
puts ">> Certificado encontrado: #{cert_id} (#{matched_cert.dig('attributes', 'name')})"

# Fetch Bundle IDs
bids_resp = asc_request("GET", "/v1/bundleIds?limit=200", jwt)
bids = bids_resp["data"] || []

def find_bundle_id(bids, identifier)
  found = bids.find { |b| b.dig("attributes", "identifier") == identifier }
  unless found
    die("El Bundle ID '#{identifier}' no existe todavía en developer.apple.com -> Identifiers. Créalo primero y vuelve a lanzar el workflow.")
  end
  found["id"]
end

main_bid_id = find_bundle_id(bids, main_bundle_id)
widgets_bid_id = find_bundle_id(bids, widgets_bundle_id)
watch_bid_id = find_bundle_id(bids, watch_bundle_id)
watch_widgets_bid_id = find_bundle_id(bids, watch_widgets_bundle_id)
puts ">> Bundle IDs encontrados: main=#{main_bid_id} (#{main_bundle_id}), widgets=#{widgets_bid_id} (#{widgets_bundle_id}), watch=#{watch_bid_id} (#{watch_bundle_id}), watch_widgets=#{watch_widgets_bid_id} (#{watch_widgets_bundle_id})"

# Auto-enable Sign in with Apple (APPLE_ID_AUTH) capability on the main iOS Bundle ID if not yet present
begin
  caps_resp = asc_request("GET", "/v1/bundleIds/#{main_bid_id}/bundleIdCapabilities", jwt)
  caps = caps_resp["data"] || []
  has_apple_signin = caps.any? { |c| c.dig("attributes", "capabilityType") == "APPLE_ID_AUTH" }
  if has_apple_signin
    puts ">> Capacidad Sign in with Apple (APPLE_ID_AUTH) ya activa en #{main_bundle_id}."
  else
    puts ">> Activando capacidad Sign in with Apple (APPLE_ID_AUTH) en #{main_bundle_id}..."
    asc_request(
      "POST",
      "/v1/bundleIdCapabilities",
      jwt,
      {
        data: {
          type: "bundleIdCapabilities",
          attributes: {
            capabilityType: "APPLE_ID_AUTH",
            settings: [
              {
                key: "APPLE_ID_AUTH_APP_CONSENT",
                options: [{ key: "PRIMARY_APP_CONSENT" }],
              },
            ],
          },
          relationships: {
            bundleId: { data: { type: "bundleIds", id: main_bid_id } },
          },
        },
      }
    )
    puts ">> Capacidad APPLE_ID_AUTH activada correctamente en #{main_bundle_id}."
  end
rescue => e
  warn "AVISO: No se pudo verificar/activar APPLE_ID_AUTH automáticamente (#{e.message})."
end

# Fetch ALL App Store profiles (including INVALID ones left behind after editing Bundle ID capabilities)
profiles_resp = asc_request(
  "GET",
  "/v1/profiles?filter[profileType]=IOS_APP_STORE&include=bundleId,certificates&limit=100",
  jwt
)
existing_profiles = profiles_resp["data"] || []

def ensure_profile(jwt, existing_profiles, bid_id, bundle_identifier, cert_id, label, app_group_id, required_entitlements = [])
  # Scope profile name by bundle_identifier so Lab TestFlight (com.improving.health.ios) and
  # Public App Store (com.improving.health.appstore) NEVER collide or delete each other's profiles!
  profile_name = "Improving CI #{bundle_identifier}"
  legacy_name = (bundle_identifier.start_with?("com.improving.health.ios")) ? "Improving AppStore CI #{label}" : nil
  matched = existing_profiles.find do |p|
    p_state = p.dig("attributes", "profileState")
    p_bid = p.dig("relationships", "bundleId", "data", "id")
    p_certs = (p.dig("relationships", "certificates", "data") || []).map { |c| c["id"] }
    p_state == "ACTIVE" && p_bid == bid_id && p_certs.include?(cert_id)
  end

  if matched
    raw_content = Base64.decode64(matched.dig("attributes", "profileContent") || "")
    has_group = app_group_id.empty? || raw_content.include?(app_group_id)
    missing_ents = required_entitlements.reject { |ent| raw_content.include?(ent) }
    if has_group && missing_ents.empty?
      puts ">> Reutilizando perfil App Store activo para #{bundle_identifier}: #{matched.dig('attributes', 'name')}"
      return matched
    else
      puts ">> El perfil existente '#{matched.dig('attributes', 'name')}' carece de #{([app_group_id].reject { |_| has_group } + missing_ents).join(', ')}; regenerando..."
    end
  end

  # Delete ONLY stale/invalid/duplicate profiles belonging to THIS bundle_identifier (never touch sibling apps!)
  to_delete = existing_profiles.select do |p|
    pname = p.dig("attributes", "name")
    p_bid = p.dig("relationships", "bundleId", "data", "id")
    pname == profile_name || (legacy_name && pname == legacy_name && p_bid == bid_id) || (matched && p["id"] == matched["id"])
  end
  to_delete.each do |stale|
    puts ">> Eliminando perfil anterior '#{stale.dig('attributes', 'name')}' (#{stale['id']}, state=#{stale.dig('attributes', 'profileState')})..."
    asc_request("DELETE", "/v1/profiles/#{stale['id']}", jwt)
  end

  puts ">> Creando perfil IOS_APP_STORE para #{bundle_identifier}..."
  created = asc_request(
    "POST",
    "/v1/profiles",
    jwt,
    {
      data: {
        type: "profiles",
        attributes: {
          name: profile_name,
          profileType: "IOS_APP_STORE",
        },
        relationships: {
          bundleId: { data: { type: "bundleIds", id: bid_id } },
          certificates: { data: [{ type: "certificates", id: cert_id }] },
        },
      },
    }
  )
  prof = created["data"]
  raw_new = Base64.decode64(prof.dig("attributes", "profileContent") || "")
  unless app_group_id.empty? || raw_new.include?(app_group_id)
    die("El Bundle ID '#{bundle_identifier}' en developer.apple.com NO tiene asignado el App Group '#{app_group_id}'. Entra en developer.apple.com -> Identifiers -> #{bundle_identifier} -> App Groups -> Edit -> marca '#{app_group_id}' -> Save, y vuelve a lanzar el workflow.")
  end
  prof
end

main_profile = ensure_profile(jwt, existing_profiles, main_bid_id, main_bundle_id, cert_id, "Main", app_group_id, ["com.apple.developer.applesignin"])
widgets_profile = ensure_profile(jwt, existing_profiles, widgets_bid_id, widgets_bundle_id, cert_id, "Widgets", app_group_id)
watch_profile = ensure_profile(jwt, existing_profiles, watch_bid_id, watch_bundle_id, cert_id, "Watch", app_group_id)
watch_widgets_profile = ensure_profile(jwt, existing_profiles, watch_widgets_bid_id, watch_widgets_bundle_id, cert_id, "WatchWidgets", app_group_id)

profile_dirs = [
  File.expand_path("~/Library/MobileDevice/Provisioning Profiles"),
  File.expand_path("~/Library/Developer/Xcode/UserData/Provisioning Profiles"),
]
profile_dirs.each { |d| FileUtils.mkdir_p(d) }

def install_profile(profile, dirs)
  uuid = profile.dig("attributes", "uuid").to_s.strip
  die("Perfil con UUID inválido") unless uuid =~ /\A[0-9A-Fa-f-]{36}\z/
  name = profile.dig("attributes", "name").to_s.strip
  die("Perfil sin nombre") if name.empty? || name.include?("\n") || name.include?("\r")
  content = Base64.decode64(profile.dig("attributes", "profileContent") || die("Perfil sin contenido"))
  dirs.each do |d|
    dest = File.join(d, "#{uuid}.mobileprovision")
    File.binwrite(dest, content)
    File.chmod(0o600, dest)
  end
  puts ">> Instalado perfil '#{name}' (UUID=#{uuid})"
  [uuid, name]
end

main_uuid, main_name = install_profile(main_profile, profile_dirs)
widgets_uuid, widgets_name = install_profile(widgets_profile, profile_dirs)
watch_uuid, watch_name = install_profile(watch_profile, profile_dirs)
watch_widgets_uuid, watch_widgets_name = install_profile(watch_widgets_profile, profile_dirs)

# Query highest CFBundleVersion already uploaded in App Store Connect so CI never hits 409 duplicate build numbers
max_asc_build = 0
begin
  apps_resp = asc_request("GET", "/v1/apps?filter[bundleId]=#{URI.encode_www_form_component(main_bundle_id)}&limit=1", jwt)
  app_id = apps_resp.dig("data", 0, "id")
  if app_id
    builds_resp = asc_request("GET", "/v1/builds?filter[app]=#{app_id}&sort=-uploadedDate&limit=25", jwt)
    (builds_resp["data"] || []).each do |b|
      v = b.dig("attributes", "version").to_s.strip
      if v =~ /\A\d+\z/ && v.to_i > max_asc_build
        max_asc_build = v.to_i
      end
    end
  end
  puts ">> Último build detectado en App Store Connect para #{main_bundle_id}: #{max_asc_build}"
rescue => e
  warn "AVISO: No se pudo consultar el último build en App Store Connect (#{e.message}); usando respaldo automático."
end

if github_env && !github_env.empty?
  env_pairs = {
    "MAIN_PROFILE_UUID" => main_uuid,
    "MAIN_PROFILE_NAME" => main_name,
    "WIDGETS_PROFILE_UUID" => widgets_uuid,
    "WIDGETS_PROFILE_NAME" => widgets_name,
    "WATCH_PROFILE_UUID" => watch_uuid,
    "WATCH_PROFILE_NAME" => watch_name,
    "WATCH_WIDGETS_PROFILE_UUID" => watch_widgets_uuid,
    "WATCH_WIDGETS_PROFILE_NAME" => watch_widgets_name,
    "ASC_LATEST_BUILD" => max_asc_build.to_s,
  }
  File.open(github_env, "a") do |f|
    env_pairs.each do |k, v|
      die("Valor inválido para GITHUB_ENV (#{k})") if v.include?("\n") || v.include?("\r")
      f.puts "#{k}=#{v}"
    end
  end
end
puts ">> Provisioning Profiles listos (4 targets: iOS + Widgets + Watch + WatchWidgets)."
