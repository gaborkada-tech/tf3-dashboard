--[[
  Road&Rail Station Expander - hidden template for train stations.
  It has no menu category, so the construction menu does not list it
  (construction_react_util: metacons without categories are skipped).
  The GUI hook points the builder of the game's train station item at it
  when the Expander settings are used. Its createTemplateFn returns the
  modules for the game's own modular train station, which is what gets built.
]]
function data()
  return {
    type = "DYNAMIC",
    availability = { yearFrom = 0, yearTo = 0 },
    description = {
      name = _("RSE_META_PASSENGER_NAME"),
      description = _("RSE_META_PASSENGER_DESC"),
      icon = "::/stations/rail/modular_station/station_era_c.tga",
      previewIcon = "::/stations/rail/modular_station/station_era_c_preview.tga",
    },
    menuCategory = { categories = {} },   -- hidden: not shown in the menu
    params = {},
    createTemplateScript = {
      fileName = "rail_station_expander.script@metaTemplateFn",
      params = {},
    },
  }
end
