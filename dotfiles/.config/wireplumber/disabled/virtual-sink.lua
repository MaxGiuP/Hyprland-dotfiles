table.insert(alsa_monitor.rules, {
  matches = {
    {
      -- Apply this to all audio streams
      { "node.name", "matches", "virtual_output" },
    },
  },
  apply_properties = {
    ["node.description"] = "Combined Output",
    ["media.class"] = "Audio/Sink",
    ["audio.position"] = "FL,FR",
    ["node.virtual"] = true,
    ["node.name"] = "virtual_output"
  }
})
