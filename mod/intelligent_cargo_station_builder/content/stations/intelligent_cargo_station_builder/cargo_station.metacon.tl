-- Intelligent cargo station menu entry, based on the Advanced Station Builder.
local menu = ug_require "intelligent_cargo_station_builder::/stations/intelligent_cargo_station_builder/menu.lua" as {string : function() : MetaConstructionDesc}

return menu["cargo"]()
