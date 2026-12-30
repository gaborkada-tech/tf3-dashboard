--[[----------------------------------------------------------------------------
modular_station.con.lua —— 「内置宽版车站」的资源定义

★ 本文件由 `tools/gen_wide_station.py` 从**原版车站定义**自动生成，请勿手改。

与原版的差异只有三处，其余逐字相同：
  ① 所有 base 资源路径补 `::` 前缀（图标 / 预览图 / 音效 / 参数工具脚本）；
  ② 四个脚本槽（createTemplateFn / updateFn / upgradeFn / isAffectedByToolFn）
     指向本 mod 自己那份脚本 —— 注意它住在
     `content/stations/rail/modular_station/modular_station.script.lua`，
     **与 base 同相对路径**，只换了命名空间；
  ③ 12 个模板的 `menuCategory` 从 `rail_buildings` 改到 `modules_editor`。

★ 为什么脚本必须与 base 同相对路径（rev 95，实测根因）：
  mod.io 上的「Cargo & Passenger Station Range」（`gabri_cargo_catchment_1`）用
  **硬编码的脚本资源路径白名单**判断"这座车站归不归它管"：

      supported = { ["/stations/rail/modular_station/modular_station.script"] = true, ... }
      path = path:gsub("^.-::", ""):gsub("@.*$", ""):gsub("%.lua$", "")

  它会把**任何** modId 前缀剥掉再精确比对 ⇒ 换个命名空间没用、换个目录也没用。
  早先把脚本放在 `modular_station_wide/` 时，玩家用「宽度上限修改工具」换资源后，
  对方 mod 就对这座车站彻底失联：车站窗口的「车站范围」卡片消失、
  建造菜单里的范围滑块消失、运行期半径倍数不再应用（不是单纯 UI 少一块）。
  ⇒ 保持同相对路径是唯一零成本兼容解：它认得出，我们也不影响原版车站（命名空间不同）。

为什么要改 menuCategory（而不是留着 `rail_buildings`）：
  · 留着 ⇒ 建造菜单的「火车站」页会**多出 12 个条目**（与原版重名的副本），
    玩家会看到两套一模一样的车站；
  · `modules_editor` 是 ASE 自己注册的分页（menu = "MODULES"），而 MODULES 菜单会按
    `definition.moduleType` 过滤（`construction.tl:4178`）—— 本资源没有 moduleType
    ⇒ 定义**照样会被创建**（`constructionTemplate` 下标 0..11 因此有效），
    但永远不会被渲染出来。
  · 为什么不干脆写 `categories = {}`：GUI 侧 `construction_react_util.tl:1054`
    对**空分类**是 `return`（不是 continue）⇒ 整条资源一个定义都不建，
    12 个 `constructionTemplate` 下标全部失效。

★ 名称 / 描述 / 图标 / 造价 / 可用年代 / 12 个模板的顺序 —— 全部与原版逐字相同
  ⇒ 换资源之后玩家在车站列表里看到的**还是原来那个名字**（对玩家透明）。
------------------------------------------------------------------------------]]

local param_util = require "::/scripts/construction/param_util.tl"
		
function data()

local eraAStart = 1900
local eraBStart = 1950
local eraCStart = 1990

local function makeBaseParams()
	return {
		-- {
			-- key = "type",
			-- name = _("Type"),
			-- values = { _("Passenger"), _("Cargo") },
			-- defaultIndex = 1,
		-- },
		{
			key = "tracks",
			name = _("Tracks"),
			group = "tracks",
			values = { "1", "2", "3", "4", "5", "6", "7", "8" },
			defaultIndex = 1,
			displayMode = "Horizontal",
		},
		{
			key = "length",
			name = _("Length"),
			group = "tracks",
			values = { "80", "120", "160", "240", "320" },
			defaultIndex = 3,
			displayMode = "Sparse",
			formatValueScript = {
				fileName = "::/scripts/construction/param_util.script@formatLengthValueFn",
				params = {
					values = { 80, 120, 160, 240, 320 },
					forceSmallUnit = true,
				},
			},
		},
		-- {
			-- key = "head",
			-- name = _("Head"),
			-- values = { _("No"), _("Yes") },
			-- defaultIndex = 1,
		-- },
		param_util.makeTrackTypeDefaultParam(),
		param_util.makeTrackTypeHighSpeedParam(),
		param_util.makeTrackCatenaryParam(),
	}
end

local function makeCargoParams()
	local params = makeBaseParams()

	params[#params+1] = {
		key = "specialization",
		group = "specialization",
		name = _("Specialization"),
		values = { _("Universal"), _("Liquid"), _("Bulk"), _("Flatbed"), _("Goods") },
		defaultIndex = 1,
		displayMode = "Sparse",
	}

	return params
end

local function makeTemplates()
	local templates = {}
	
	local function makePassengerTemplate(from, to, icon, icon_head, previewIcon, previewIconHead)
		local yearCoefficient = from >= eraCStart and 9 or (from >= eraBStart and 3 or 1)
		table.insert(templates,{	
			configureLayerScript = {
				fileName = "::/gui/construction/construction_desc_layers.script@configureDefaultLayerFn",
				params = {
					heightmapContours = true,
				}
			},
			configureHudIconsScript = {
				fileName = "::/gui/construction/construction_desc_hud_icons.script@configureStationHudIconsFn",
				params = {
					cargo = false,
					rail = true,
				}
			},
			type = "DYNAMIC",
			availability = {
				yearFrom = from,
				yearTo = to
			},
			description = {
				name = _("Passenger Station"),
				description = _("Passenger station that can be extended with modules."),
				icon = icon,
				previewIcon = previewIcon,
				attributes = {
					noise =  { 25, -1 },
					pollution = { 45, 350 },
					maintenanceCost = { 33000 * yearCoefficient, 766000 * yearCoefficient },
					cost = { 198000 * yearCoefficient, 4596000 * yearCoefficient },
				}
			},
			data = {
				params = makeBaseParams()
			},
			menuCategory = {
				categories = {
					{
						category = "modules_editor",
						order = 9000,
					},
				},
			},
		})
		table.insert(templates,{	
			configureLayerScript = {
				fileName = "::/gui/construction/construction_desc_layers.script@configureDefaultLayerFn",
				params = {
					heightmapContours = true,
				}
			},
			configureHudIconsScript = {
				fileName = "::/gui/construction/construction_desc_hud_icons.script@configureStationHudIconsFn",
				params = {
					cargo = false,
					rail = true,
				}
			},
			type = "DYNAMIC",
			availability = {
				yearFrom = from,
				yearTo = to
			},
			description = {
				name = _("Passenger Terminus Station"),
				description = _("Passenger station that can be extended with modules."),
				icon = icon_head,
				previewIcon = previewIconHead,
				attributes = {
					noise =  { 25, -1 },
					pollution = { 45, 350 },
					maintenanceCost = { 33000 * yearCoefficient, 730000 * yearCoefficient },
					cost = { 198000 * yearCoefficient, 4380000 * yearCoefficient },
				}
			},
			data = {
				params = makeBaseParams()
			},
			menuCategory = {
				categories = {
					{
						category = "modules_editor",
						order = 9000,
					},
				},
			},
		})
	end
	makePassengerTemplate(eraAStart, eraBStart, "::/stations/rail/modular_station/station_era_a.tga", "::/stations/rail/modular_station/station_head_era_a.tga", "::/stations/rail/modular_station/station_era_a_preview.tga","::/stations/rail/modular_station/station_head_era_a_preview.tga")
	makePassengerTemplate(eraBStart, eraCStart, "::/stations/rail/modular_station/station_era_b.tga", "::/stations/rail/modular_station/station_head_era_b.tga", "::/stations/rail/modular_station/station_era_b_preview.tga","::/stations/rail/modular_station/station_head_era_b_preview.tga")
	makePassengerTemplate(eraCStart, 0, "::/stations/rail/modular_station/station_era_c.tga", "::/stations/rail/modular_station/station_head_era_c.tga", "::/stations/rail/modular_station/station_era_c_preview.tga", "::/stations/rail/modular_station/station_head_era_c_preview.tga")
	
	local function makeCargoTemplate(from, to)
		local yearCoefficient = from >= eraCStart and 9 or (from >= eraBStart and 3 or 1)
		table.insert(templates,{
			configureLayerScript = {
				fileName = "::/gui/construction/construction_desc_layers.script@configureDefaultLayerFn",
				params = {
					heightmapContours = true,
				}
			},
			configureHudIconsScript = {
				fileName = "::/gui/construction/construction_desc_hud_icons.script@configureStationHudIconsFn",
				params = {
					cargo = true,
					rail = true,
				}
			},
			type = "DYNAMIC",
			description = {
				name = _("Cargo Station"),
				description = _("Cargo station that can be extended and specialized with modules."),
				icon = "::/stations/rail/modular_station/station_cargo.tga",
				previewIcon = "::/stations/rail/modular_station/station_cargo_preview.tga",
				attributes = {
					noise =  { 25, -1 },
					pollution = { 45, 350 },
					maintenanceCost = { 23000 * yearCoefficient, 746000 * yearCoefficient },
					cost = { 138000 * yearCoefficient, 4476000 * yearCoefficient },
				}
			},
			data = {
				params = makeCargoParams()
			},
			availability = {
				yearFrom = from,
				yearTo = to
			},
			menuCategory = {
				categories = {
					{
						category = "modules_editor",
						order = 9000,
					},
				},
			},
		})
		table.insert(templates, {	
			configureLayerScript = {
				fileName = "::/gui/construction/construction_desc_layers.script@configureDefaultLayerFn",
				params = {
					heightmapContours = true,
				}
			},
			configureHudIconsScript = {
				fileName = "::/gui/construction/construction_desc_hud_icons.script@configureStationHudIconsFn",
				params = {
					cargo = true,
					rail = true,
				}
			},
			type = "DYNAMIC",
			description = {
				name = _("Cargo Terminus Station"),
				description = _("Cargo station that can be extended and specialized with modules."),
				icon = "::/stations/rail/modular_station/station_cargo_head.tga",
				previewIcon = "::/stations/rail/modular_station/station_cargo_head_preview.tga",
				attributes = {
					noise =  { 25, -1 },
					pollution = { 45, 350 },
					maintenanceCost = { 23000 * yearCoefficient, 730000 * yearCoefficient },
					cost = { 138000 * yearCoefficient, 4380000 * yearCoefficient },
				}
			},
			data = {
				params = makeCargoParams()
			},
			availability = {
				yearFrom = from,
				yearTo = to
			},
			menuCategory = {
				categories = {
					{
						category = "modules_editor",
						order = 9000,
					},
				},
			},
		})
	end
	makeCargoTemplate(eraAStart, eraBStart)
	makeCargoTemplate(eraBStart, eraCStart)
	makeCargoTemplate(eraCStart, 0)

	return templates
end

return { 
	configureLayerScript = {
		fileName = "::/gui/construction/construction_desc_layers.script@configureDefaultLayerFn",
		params = {
			heightmapContours = true,
		}
	},
	namePrefix = _("{townName} Station"),
	subConstructionNamePrefix = "{constructionName}",
	description = {
		name = _("Train Station"),
		description = _("Modular train station for cargo and passengers."),
		icon = "::/stations/rail/modular_station/station_cargo.tga",
		previewIcon = "::/stations/rail/modular_station/tmp_train_station.tga",
	},
	availability = {
		yearFrom = 0,
		yearTo = 0
	},
	order = 1000,
	soundConfig = {
		soundSet = { 
			name = "::/stations/rail/sound/modular_rail_station.snd" 
		},
		effects = {
			select =  {
				"::/stations/rail/sound/selected_passengertrainstation2.wav"
			},
		},
		builderAudioRes = "::/gui/construction/sound/buildoze_construction_large.builder_audio",
	},
	constructionTemplates = makeTemplates(),
	createTemplateScript = {
		fileName = "advanced_station_editor::/stations/rail/modular_station/modular_station.script@createTemplateFn",
		params = {
		}
	},
	updateScript = {
		fileName = "advanced_station_editor::/stations/rail/modular_station/modular_station.script@updateFn",
		params = {
		}
	},
	upgradeScript = {
		fileName = "advanced_station_editor::/stations/rail/modular_station/modular_station.script@upgradeFn",
		params = {
		}
	},
	isAffectedByToolScript = {
		fileName = "advanced_station_editor::/stations/rail/modular_station/modular_station.script@isAffectedByToolFn",
		params = {
		}
	},
}

end
