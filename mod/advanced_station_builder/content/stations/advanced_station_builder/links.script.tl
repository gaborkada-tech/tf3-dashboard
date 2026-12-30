-- The game script of Advanced Station Builder (links.gs.lua): after a station with a throat is built, it joins the
-- station's track ends to the throat tracks that start half a meter beyond them, by the throat track's first piece
-- or a short link piece (links.join, throat.lua). It writes one line to the game's log for every station it joins,
-- starting with "Advanced Station Builder:", with the heights at the joins.
-- Before the joins, it moves the throats and passthrough tracks to the station's height where the game placed them
-- higher or lower (links.level).
--
-- Before that, it builds every station of this mod anew without the marker that keeps it from snapping while it is
-- placed (mod.script.lua, links.unmark), so that a built station has the snap nodes of the game's own station.
--
-- After every build of a station of this mod it tells the menus at once (advancedStationBuilderBuilt), and they
-- leave construction mode (gui/construction/advanced_station_builder_limits.script.tl).
-- Every update of a ghost that still lies on top of a large station just built takes the game seconds; the ghost
-- has to be gone before anything else happens. So the throat work waits until construction mode has been left.

local record LinksState
	previewPosition : {x : number, y : number, z : number}
end

local record Link
	from : {number}
	to : {number}
	-- the piece takes the street or track type of the piece at its `to` end, or with "from" at its `from` end
	typeAt : string
end

-- a signal of a throat, in the world (throat.signalsOf, signals.lua)
local record Signal
	position : {number}
	heading : {number}
	oneWay : boolean
	rightOfTrain : boolean
	model : string
end

-- a built station whose links are still to be laid (and then the signals of its throats put up)
local record Job
	links : {Link}
	signals : {Signal}
	tries : integer
	-- the height the throats' construction was placed at, and the station's (nil if not found)
	throatHeight : number
	stationHeight : number
	-- where the nodes of the throats and passthrough tracks lie, as built (links.trackNodes)
	nodes : {{number}}
end

local record LinksGuiState
	jobs : {Job}
end

-- the free tracks of a built station (tracks_<kind>.con of this mod), as plain values: what kind of station, its
-- settings, and where the origin and the axes of its coordinates lie in the world
local record Built
	kind : string
	params : {string : any}
	origin : {number}
	axes : {{number}}
	-- the height the station built with them was placed at (nil if not found)
	stationHeight : number
end

local PREFIX = "Advanced Station Builder: "
-- how many looks for the new tracks before the links are laid all the same (and found missing)
local MAX_TRIES = 300
-- how many frames the throat work waits for construction mode to be left, at most
local MAX_WAIT = 120
local FOLDER = "advanced_station_builder::/stations/advanced_station_builder/"
-- the settings the layout reads (menu.lua)
local KEYS = { "tracks", "length", "passthrough", "passthroughPosition", "buildingSize", "buildings", "buildingChoice",
	"buildingPosition", "specialization", "trackType", "catenary", "year", "throat", "lineTracks", "throatDesign",
	"throatDesignOneLine", "lineAt", "flip", "asbThroatRadius", "signals" }

local function builtOf(con : Proposal.ConstructionEntity, kind : string) : Built
	local source = (con.construction and con.construction.params or {}) as {string : any}
	local params : {string : any} = {}
	for __, key in ipairs(KEYS) do
		params[key] = source[key]
	end
	local function at(x : number, y : number, z : number) : {number}
		local w = con.transf:transformPosition(api.type.Vec3f.new(x, y, z))
		return { w.x, w.y, w.z }
	end
	local origin = at(0, 0, 0)
	local axes : {{number}} = {}
	for i, p in ipairs({ at(1, 0, 0), at(0, 1, 0), at(0, 0, 1) }) do
		axes[i] = { p[1] - origin[1], p[2] - origin[2], p[3] - origin[3] }
	end
	return { kind = kind, params = params, origin = origin, axes = axes }
end

local function worldOf(built : Built, p : {number}) : {number}
	local o, a = built.origin, built.axes
	return {
		o[1] + p[1] * a[1][1] + p[2] * a[2][1] + p[3] * a[3][1],
		o[2] + p[1] * a[1][2] + p[2] * a[2][2] + p[3] * a[3][2],
		o[3] + p[1] * a[1][3] + p[2] * a[2][3] + p[3] * a[3][3],
	}
end

-- The signals of the throats of a station, in the world.
local function signalsOf(built : Built) : {Signal}
	local layout = ug_require(FOLDER .. "layout.lua") as {string : function(...: any) : any}
	local throat = ug_require(FOLDER .. "throat.lua") as {string : function(...: any) : any}
	local plan = layout["plan"](built.kind, built.params)
	local list : {Signal} = {}
	for __, s in ipairs(throat["signalsOf"](plan, built.params) as {{string : any}}) do
		local p = s["position"] as {number}
		local h = s["heading"] as {number}
		local here = worldOf(built, p)
		local ahead = worldOf(built, { p[1] + h[1], p[2] + h[2], p[3] + h[3] })
		list[#list + 1] = {
			position = here,
			heading = { ahead[1] - here[1], ahead[2] - here[2], ahead[3] - here[3] },
			oneWay = s["oneWay"] as boolean,
			rightOfTrain = s["rightOfTrain"] as boolean,
			model = s["model"] as string,
		}
	end
	return list
end

-- The link pieces of the free tracks of a station, in the world.
local function linksOf(built : Built) : {Link}
	local layout = ug_require(FOLDER .. "layout.lua") as {string : function(...: any) : any}
	local throat = ug_require(FOLDER .. "throat.lua") as {string : function(...: any) : any}
	local plan = layout["plan"](built.kind, built.params)
	local wanted = throat["linksOf"](plan, built.params) as {{string : {number}}}
	local links : {Link} = {}
	for __, link in ipairs(wanted) do
		links[#links + 1] = { from = worldOf(built, link["from"]), to = worldOf(built, link["to"]),
			typeAt = (link as {string : any})["typeAt"] as string }
	end
	return links
end

-- Where the nodes of the free tracks of a station lie, in the world.
local function nodesOf(built : Built) : {{number}}
	local links = ug_require(FOLDER .. "links.lua") as {string : function(...: any) : any}
	local list : {{number}} = {}
	for __, p in ipairs(links["trackNodes"](built.kind, built.params) as {{number}}) do
		list[#list + 1] = worldOf(built, p)
	end
	return list
end

-- The link pieces and signals of a built station, queued for guiUpdate to lay once the new tracks are there.
local function queue(built : Built, guiState : GameScriptState<LinksGuiState>)
	local found : {any} = { pcall(linksOf, built) }
	-- the nodes of the tracks, to move them to the station's height (links.level)
	local placed : {any} = { pcall(nodesOf, built) }
	if not placed[1] then
		log.message(PREFIX .. "the tracks' nodes could not be worked out: " .. tostring(placed[2]))
	end
	local nodes = (placed[1] and placed[2] or {}) as {{number}}
	if not found[1] then
		log.message(PREFIX .. "the throat links could not be worked out: " .. tostring(found[2]))
	elseif #(found[2] as {Link}) > 0 or #nodes > 0 then
		-- (and the signals, put up once the links are laid)
		local signalled : {any} = { pcall(signalsOf, built) }
		if not signalled[1] then
			log.message(PREFIX .. "the throat signals could not be worked out: " .. tostring(signalled[2]))
		end
		local guiStateData = guiState:get() or {}
		local jobs = guiStateData.jobs or {}
		jobs[#jobs + 1] = { links = found[2] as {Link}, signals = signalled[1] and signalled[2] as {Signal} or nil, tries = 0,
			throatHeight = built.origin[3], stationHeight = built.stationHeight, nodes = nodes }
		guiStateData.jobs = jobs
		guiState:set(guiStateData)
	end
end

-- built stations whose throat work waits for construction mode to be left, and for how many frames it has waited
local waiting : {Built} = {}
local waited = 0
-- the stations just built with the marker that keeps them from snapping while they are placed: built anew without
-- it (links.unmark) before their throats are joined to them, which then waits in `unmarked` for the next frame
local marked : {Engine.Entity} = {}
local unmarking = false
local unmarked : {Built} = nil
-- how many frames the throat work waits for the game's answer to that build, at most, and the stations it waits for
local MAX_UNMARK_WAIT = 600
local unmarkWaited = 0
local unmarkFor : {Built} = nil

local subscribed = false
local updateDiagnosticLogged = false
local guiEventDiagnosticLogged = false

log.message("Advanced Station Builder: links GameScript module loaded")

return {
	update = function(_userParams : table, state : GameScriptState<LinksState>, _dt : number) : any
		if not updateDiagnosticLogged then
			updateDiagnosticLogged = true
			log.message("Advanced Station Builder: links update callback invoked")
		end
		if not subscribed then
			subscribed = true
			state:subscribeToNoEvents()
			state:subscribeToEvent("builder.proposalApply")
			state:subscribeToEvent("intelligentCargoStationBuilder.previewPosition.engine")
			log.message("Advanced Station Builder: subscribed to preview test event")
		end
		return nil
	end,

	handleEvent = function(_userParams : table, state : GameScriptState<LinksState>,
			src : string, id : string, name : string, param : any) : any
		if name ~= "intelligentCargoStationBuilder.previewPosition.engine" then
			return nil
		end
		local position = type(param) == "table" and param.position or nil
		if type(position) ~= "table" or type(position.x) ~= "number"
				or type(position.y) ~= "number" or type(position.z) ~= "number" then
			log.message(PREFIX .. "preview bridge received invalid position; src=" .. tostring(src)
				.. "; id=" .. tostring(id))
			return nil
		end
		local data = state:get() or {}
		data.previewPosition = { x = position.x, y = position.y, z = position.z }
		state:set(data)
		log.message(PREFIX .. string.format("preview bridge stored position=(%.3f, %.3f, %.3f)",
			position.x, position.y, position.z))
		return nil
	end,

	guiHandleEvent = function(_userParams : table, _state : GameScriptStateReadOnly<LinksState>,
			guiState : GameScriptState<LinksGuiState>, src : string, id : string, name : string, param : any) : any
		if not guiEventDiagnosticLogged then
			guiEventDiagnosticLogged = true
			log.message("Advanced Station Builder: links guiHandleEvent invoked; src="
				.. tostring(src) .. "; id=" .. tostring(id) .. "; name=" .. tostring(name))
		end
		-- Temporary diagnostic: use this already-active GameScriptWithGui receiver to verify
		-- that fireGuiScriptEvent reaches a real guiHandleEvent callback.
		if name == "intelligentCargoStationBuilder.previewPosition" then
			local position = type(param) == "table" and param.position or nil
			local coordinates = "unavailable"
			if type(position) == "table" then
				coordinates = string.format("(%.3f, %.3f, %.3f)",
					tonumber(position.x) or 0,
					tonumber(position.y) or 0,
					tonumber(position.z) or 0)
			end
			log.message("Advanced Station Builder: preview test event RECEIVED; src="
				.. tostring(src) .. "; id=" .. tostring(id)
				.. "; available=" .. tostring(type(param) == "table" and param.available == true)
				.. "; position=" .. coordinates
				.. "; reason=" .. tostring(type(param) == "table" and param.reason or nil)
				.. "; recipe=" .. tostring(type(param) == "table" and param.recipe or nil))
			if type(param) == "table" and type(param.position) == "table" then
				local sent : {any} = { pcall(function()
					cmd.sendCommand(cmd.makeScriptingSendEventCmd(
						"advanced_station_builder::/stations/advanced_station_builder/links.gs.lua",
						"mainView",
						"intelligentCargoStationBuilder.previewPosition.engine",
						param
					))
				end) }
				if not sent[1] then
					log.message(PREFIX .. "preview bridge command failed: " .. tostring(sent[2]))
				end
			end
			return nil
		end
		if name ~= "builder.proposalApply" then
			return nil
		end
		local proposalAndData = param as {Proposal, ProposalData}
		local proposal = proposalAndData and proposalAndData[1]
		if proposal == nil or proposal.toAdd == nil then
			return nil
		end
		-- A station of this mod built: the menus are told before anything else is done. Every station of this mod is
		-- the game's own modular station, with this mod's settings: Min. Radius (asbThroatRadius) is among them for
		-- every kind, also where it is grayed out; the game's own station has no such setting.
		for __, con in ipairs(proposal.toAdd) do
			local fileName = con.fileName as string
			local ours = fileName:find("advanced_station_builder", 1, true) ~= nil
			if not ours and fileName:find("modular_station.con", 1, true) then
				local params = (con.construction and con.construction.params or {}) as {string : any}
				ours = params["asbThroatRadius"] ~= nil
			end
			if ours then
				local told : {any} = { pcall(api.gui.fireReactEvent, "advancedStationBuilderBuilt", {}) }
				if not told[1] then
					log.message(PREFIX .. "could not tell the menus about the build: " .. tostring(told[2]))
				end
				break
			end
		end
		-- this mod's stations, to be built anew without the marker (guiUpdate)
		local entities : {Engine.Entity} = {}
		for __, e in ipairs(((param as {any})[3] or {}) as {any}) do
			entities[#entities + 1] = (type(e) == "table" and (e as {Engine.Entity})[1] or e) as Engine.Entity
		end
		local links = ug_require(FOLDER .. "links.lua") as {string : function(...: any) : any...}
		local found : {any} = { pcall(links["markedStations"], entities) }
		if found[1] then
			for __, entity in ipairs(found[2] as {Engine.Entity}) do
				marked[#marked + 1] = entity
			end
		else
			log.message(PREFIX .. "the stations just built could not be read: " .. tostring(found[2]))
		end
		-- the stations of this mod built: where they were placed, for the height of their tracks
		local stations : {{number}} = {}
		for __, con in ipairs(proposal.toAdd) do
			local fileName = con.fileName as string
			local params = (con.construction and con.construction.params or {}) as {string : any}
			if fileName:find("modular_station.con", 1, true) and params["asbThroatRadius"] ~= nil then
				local o = con.transf:transformPosition(api.type.Vec3f.new(0, 0, 0))
				stations[#stations + 1] = { o.x, o.y, o.z }
			end
		end
		-- the free tracks of this mod's stations: their throat work waits (guiUpdate)
		for __, con in ipairs(proposal.toAdd) do
			local fileName = con.fileName as string
			local kind : string = nil
			if fileName:find("advanced_station_builder", 1, true) then
				-- (passenger, cargo, passenger_terminus, or cargo_terminus)
				kind = fileName:match("tracks_([%a_]+)%.con")
			end
			if kind ~= nil then
				local built : {any} = { pcall(builtOf, con, kind) }
				if built[1] then
					local b = built[2] as Built
					-- (the station placed by the same point: the same place along the ground)
					for __, s in ipairs(stations) do
						if math.abs(s[1] - b.origin[1]) < 0.01 and math.abs(s[2] - b.origin[2]) < 0.01 then
							b.stationHeight = s[3]
						end
					end
					waiting[#waiting + 1] = b
				else
					log.message(PREFIX .. "the built throats could not be read: " .. tostring(built[2]))
				end
			end
		end
		return nil
	end,

	guiUpdate = function(_userParams : table, _state : GameScriptStateReadOnly<LinksState>, guiState : GameScriptState<LinksGuiState>)
		-- the throat work of the stations just built, once construction mode has been left (or after MAX_WAIT frames),
		-- after the stations have been built anew without the marker
		if unmarking then
			unmarkWaited = unmarkWaited + 1
			if unmarkWaited >= MAX_UNMARK_WAIT then
				log.message(PREFIX .. "no answer to building the stations anew without the marker: their throats are joined all the same")
				unmarking = false
				unmarked = unmarkFor
			end
		end
		if unmarked ~= nil then
			local stations = unmarked
			unmarked, unmarkFor = nil, nil
			for __, built in ipairs(stations) do
				queue(built, guiState)
			end
		end
		if (#waiting > 0 or #marked > 0) and not unmarking then
			waited = waited + 1
			local shown : {any} = { pcall(api.gui.byId.isVisibleRecursive, "menu.construction.react") }
			if (shown[1] and shown[2] == false) or waited >= MAX_WAIT then
				local stations, toUnmark = waiting, marked
				waiting, marked, waited = {}, {}, 0
				if #toUnmark == 0 then
					for __, built in ipairs(stations) do
						queue(built, guiState)
					end
				else
					unmarking, unmarkWaited, unmarkFor = true, 0, stations
					local links = ug_require(FOLDER .. "links.lua") as {string : function(...: any) : any...}
					local sent : {any} = { pcall(links["unmark"], toUnmark, function(count : integer, success : boolean)
						-- (an answer after the wait above has ended changes nothing more)
						if unmarkFor ~= stations then
							return
						end
						log.message(PREFIX .. tostring(count) .. " stations built anew without the marker: "
							.. (success and "done" or "REFUSED (tracks cannot be joined to their open track ends by hand)"))
						unmarking = false
						unmarked = stations
					end) }
					if not sent[1] then
						log.message(PREFIX .. "the stations could not be built anew without the marker: " .. tostring(sent[2]))
						unmarking = false
						unmarked = stations
					end
				end
			end
		end
		local guiStateData = guiState:get()
		if guiStateData == nil or guiStateData.jobs == nil or #guiStateData.jobs == 0 then
			return
		end
		local links = ug_require(FOLDER .. "links.lua") as {string : function(...: any) : any...}
		local waiting : {Job} = {}
		for __, job in ipairs(guiStateData.jobs) do
			job.tries = job.tries + 1
			-- as soon as the tracks at both ends of every link are there (the game builds them a moment after the
			-- build is applied)
			local ready : {any} = { pcall(links["ready"], job.links) }
			if (ready[1] and ready[2]) or job.tries >= MAX_TRIES then
				local signals = job.signals
				local joined = false
				local function joinAll()
					-- (once, whatever happens in the move)
					if joined then
						return
					end
					joined = true
					if #job.links == 0 then
						return
					end
					local outcome : {any} = { pcall(links["join"], job.links, job.throatHeight, function(sent : integer, missing : integer,
							success : boolean, replaced : integer, heights : string)
						log.message(PREFIX .. "throats joined to the station: " .. tostring(sent) .. " joins "
							.. (success and "built" or "REFUSED") .. " (" .. tostring(replaced or 0) .. " by the throat's first piece), "
							.. tostring(missing) .. " found no track at one end; " .. tostring(heights))
						-- the signals of the throats, on the track as built
						if signals ~= nil and #signals > 0 then
							local placer = ug_require(FOLDER .. "signals.lua") as {string : function(...: any) : any}
							local placed : {any} = { pcall(placer["place"], signals, function(count : integer, notFound : integer, built : boolean, details : {string}, builtCount : integer)
								log.message(PREFIX .. "throat signals: " .. tostring(builtCount or 0) .. " of " .. tostring(count)
									.. " built, " .. tostring(notFound) .. " found no track" .. (built and "" or " (some REFUSED)"))
								for __, line in ipairs(details or {}) do
									log.message(PREFIX .. "  " .. line)
								end
							end) }
							if not placed[1] then
								log.message(PREFIX .. "the throat signals could not be put up: " .. tostring(placed[2]))
							end
						end
					end) }
					if not outcome[1] then
						log.message(PREFIX .. "the throat links could not be laid: " .. tostring(outcome[2]))
					end
				end
				-- First the tracks to the station's height (links.level), then the joins and signals where the
				-- tracks are then. Whatever goes wrong in the move, the joins are made all the same.
				local step = job.stationHeight ~= nil and job.throatHeight - job.stationHeight or 0
				local levelled : {any} = { pcall(links["level"], job.nodes or {}, step, function(moved : integer, text : string)
					log.message(PREFIX .. text)
					if moved > 0 then
						for __, link in ipairs(job.links) do
							link.to[3] = link.to[3] - step
						end
						for __, s in ipairs(signals or {}) do
							s.position[3] = s.position[3] - step
						end
					end
					joinAll()
				end) }
				if not levelled[1] then
					log.message(PREFIX .. "the tracks could not be moved to the station's height: " .. tostring(levelled[2]))
					joinAll()
				end
			else
				waiting[#waiting + 1] = job
			end
		end
		guiStateData.jobs = waiting
		guiState:set(guiStateData)
	end,
}
