-- WirePlumber user override: expose persistent bluez_input loopback source
-- for LE Audio (bap-duplex) headsets as well as Classic HSP/HFP headsets,
-- so LE Audio headsets stay visible in Audio Input settings while idle in 48kHz bap-sink.

cutils = require ("common-utils")
mutils = require ("monitor-utils")

log = Log.open_topic ("s-monitors-bluez")

config = {}
config.rules = Conf.get_section_as_json ("monitor.bluez.rules", Json.Array {})

LOOPBACK_SOURCE_ID = 128
DEVICE_SOURCE_ID = 0

function CreateDeviceLoopbackSource (dev_props, dev_id)
  local dev_name = dev_props["api.bluez5.address"] or dev_props["device.name"]
  local dec_desc = dev_props["device.description"] or dev_props["device.name"]
      or dev_props["device.nick"] or dev_props["device.alias"] or "bluetooth-device"
  local target_object = mutils.get_bluez_node_name ("bluez_input",
      dev_props["api.bluez5.address"], dev_props["device.name"], DEVICE_SOURCE_ID)

  -- sanitize description, replace ':' with ' '
  dec_desc = dec_desc:gsub("(:)", " ")

  log:info("create BT source loopback node: " .. dev_name)

  -- apply properties from the rules in the configuration file
  local playback_props = JsonUtils.match_rules_update_properties (config.rules, {
    ["node.name"] = string.format ("bluez_input.%s", dev_name),
    ["node.description"] = string.format ("%s", dec_desc),
    ["node.virtual"] = false,
    ["audio.position"] = "[MONO]",
    ["media.class"] = "Audio/Source",
    ["device.id"] = dev_id,
    ["card.profile.device"] = DEVICE_SOURCE_ID,
    ["device.routes"] = "1",
    ["priority.session"] = 2010,
    ["bluez5.loopback"] = true,
  })

  local args = Json.Object {
    ["capture.props"] = Json.Object {
      ["node.name"] = string.format ("bluez_capture_internal.%s", dev_name),
      ["media.class"] = "Stream/Input/Audio/Internal",
      ["node.description"] =
          string.format ("Bluetooth internal capture stream for %s", dec_desc),
      ["audio.channels"] = 1,
      ["audio.position"] = "[MONO]",
      ["bluez5.loopback"] = true,
      ["stream.dont-remix"] = true,
      ["node.passive"] = true,
      ["node.dont-fallback"] = true,
      ["node.linger"] = true,
      ["state.restore-props"] = false,
      ["target.object"] = target_object,
    },
    ["playback.props"] = Json.Object (playback_props:parse ())
  }
  return LocalModule("libpipewire-module-loopback", args:get_data(), {})
end

function IsA2dpDuplexProfile (spa_device, profile)
  if not profile.name:find ("^a2dp%-") then
    return false
  end
  for p in spa_device:iterate_params ("EnumRoute") do
    local route = cutils.parseParam (p, "EnumRoute")
    if route and route.direction == "Input" and route.profiles then
      for _, v in pairs (route.profiles) do
        if v == profile.index then
          return true
        end
      end
    end
  end
  return false
end

SimpleEventHook {
  name = "monitor/bluez/create-loopback-node",
  interests = {
    EventInterest {
      Constraint { "event.type", "=", "create-bluez-device-loopback-node" },
    },
  },
  execute = function (event)
    local spa_device = event:get_subject ()

    local props = spa_device.properties
    local device_name = props ["device.name"]

    log:debug (spa_device, "Checking loopbacks on BT device: " .. device_name)

    -- Check if the device supports headset or LE Audio bap-duplex profile
    local has_headset_profile = false
    for p in spa_device:iterate_params("EnumProfile") do
      local profile = cutils.parseParam (p, "EnumProfile")
      if profile.name:find ("headset") or profile.name == "bap-duplex" then
        has_headset_profile = true
      end
    end

    if has_headset_profile then
      if Settings.get_boolean ("bluetooth.autoswitch-to-headset-profile") then
        local source_loopback = spa_device:get_managed_object (LOOPBACK_SOURCE_ID)
        if source_loopback == nil then
          source_loopback = CreateDeviceLoopbackSource (props, spa_device["bound-id"])
          spa_device:store_managed_object(LOOPBACK_SOURCE_ID, source_loopback)
          log:debug (spa_device, "created loopback source for BT device: " .. device_name)
        end
      else
        local is_current_profile_headset = false
        for p in spa_device:iterate_params("Profile") do
          local profile = cutils.parseParam (p, "Profile")
          if profile.name:find ("headset") or profile.name == "bap-duplex" or
              IsA2dpDuplexProfile (spa_device, profile) then
            is_current_profile_headset = true
          end
          break
        end

        if is_current_profile_headset then
          local source_loopback = spa_device:get_managed_object (LOOPBACK_SOURCE_ID)
          if source_loopback == nil then
            source_loopback = CreateDeviceLoopbackSource (props, spa_device["bound-id"])
            spa_device:store_managed_object(LOOPBACK_SOURCE_ID, source_loopback)
            log:debug (spa_device, "created loopback source for BT device: " .. device_name)
          end
        else
          spa_device:store_managed_object(LOOPBACK_SOURCE_ID, nil)
          log:debug (spa_device, "destroyed loopback source for BT device: " .. device_name)
        end
      end
    end
  end
}:register ()
