-- Auto Signals: game script.
--
-- Engine side (handleEvent): after every applied build proposal, looks for a
-- newly placed rail signal with "Auto signals" switched on and queues a job.
-- GUI side (guiUpdate): runs new jobs. It follows the track from the signal
-- until the next signal, switch or station and rebuilds the passed edges with
-- extra signals of the same type. The build command is sent from guiUpdate,
-- which is the variant tested in game (the first attempt from the engine side
-- used a callback, which the game script update does not allow).
--
-- The track walk follows the TPF2 mod AutoSig (autosig2).

local ENABLED_KEY = "auto_signals_enabled" -- values { Off, On }
local SPACING_KEY = "auto_signals_spacing" -- slider, 100..2000 m in 50 m steps
local REPLACE_KEY = "auto_signals_replace" -- values { No, Yes }
local DIRECTION_KEY = "auto_signals_direction" -- values { Forward, Backward }
-- Must match mod.script.lua.
local MIN_DISTANCE = 100
local MAX_DISTANCE = 2000
local STEP = 50
local DEFAULT_DISTANCE = 350
local MAX_EDGES = 1000   -- safety limit for the track walk
local MAX_JOBS = 20
local STATE_VERSION = 2  -- bump when the event subscriptions change

local function log(msg)
	debugPrint("[auto_signals] " .. tostring(msg))
end

-- Params as stored on the built signal (1-based indices) -> metres, nil = off.
-- An option that was never touched can arrive as 0 (or be missing).
local function distanceFromParams(params)
	if type(params) ~= "table" or params[ENABLED_KEY] ~= 2 then return nil end
	local idx = math.floor(tonumber(params[SPACING_KEY]) or 0)
	if idx < 1 then return DEFAULT_DISTANCE end
	return math.min(MIN_DISTANCE + (idx - 1) * STEP, MAX_DISTANCE)
end

-- Position along the edge (in metres from node0) of every signal on it.
-- isLeft = true: the signal found with getSignal(edge, false) (like AutoSig).
local function findAllSignalPos(edgeEntity)
	local tn = api.engine.getComponent(edgeEntity, api.type.ComponentType.TRANSPORT_NETWORK)
	local signals = {}
	local length = 0
	if not tn then return signals, length end
	local sections = {}
	for i, e in ipairs(tn.edges) do
		local l = e.geometry.length
		sections[i] = { length, length + l }
		length = length + l
	end
	for i, sec in ipairs(sections) do
		local id = api.type.EdgeId.new(edgeEntity, i - 1)
		local f = api.engine.system.signalSystem.getSignal(id, false)
		local r = api.engine.system.signalSystem.getSignal(id, true)
		f = f and f.entity or -1
		r = r and r.entity or -1
		if f > 0 then signals[f] = { pos = sec[2], isLeft = true } end
		if r > 0 then signals[r] = { pos = sec[1], isLeft = false } end
	end
	return signals, length
end

local function sortedValues(tbl, backward)
	local out = {}
	for _, v in pairs(tbl) do out[#out + 1] = v end
	table.sort(out, function(a, b)
		if backward then return a.pos > b.pos end
		return a.pos < b.pos
	end)
	return out
end

local function isOneWay(signalEntity, eo)
	local list = api.engine.getComponent(signalEntity, api.type.ComponentType.SIGNAL_LIST)
	local s = list and list.signals and list.signals[1]
	if s and s.type == api.type.Signal.Type.ONE_WAY_SIGNAL then
		return true
	end
	-- signal construction param "oneWay": values { Yes, No }
	return type(eo.params) == "table" and eo.params.oneWay == 1
end

local function isStation(edgeEntity)
	local ok, con = pcall(api.engine.system.streetConnectorSystem.getConstructionEntityForEdge, edgeEntity)
	return ok and con ~= nil and con >= 0
end

-- Plans the new signals. Returns a list of
-- { edge, positions = {param 0..1}, left, remove = {signal entities} }.
-- replace = true: do not stop at signals of the same direction, remove them.
-- backward = true: walk against the signal's direction (the placed signal is
-- the last one of the section, e.g. in front of a station).
local function plan(signalEntity, distance, replace, backward)
	local edgeEntity = api.engine.system.streetSystem.getEdgeForEdgeObject(signalEntity)
	if not edgeEntity or edgeEntity < 0 then return nil, "signal has no edge" end
	local edgeComp = api.engine.getComponent(edgeEntity, api.type.ComponentType.BASE_EDGE)
	local signals, edgeLength = findAllSignalPos(edgeEntity)
	local newSig = signals[signalEntity]
	if not newSig then return nil, "signal not found in the signal system" end

	local edgeList = { {
		entity = edgeEntity,
		comp = edgeComp,
		isBackward = (newSig.isLeft ~= (backward and true or false)),
		length = edgeLength,
		startPos = 0,
		endPos = edgeLength,
	} }

	local finished, stopReason = false, nil
	do
		local first = edgeList[1]
		local stops = {}
		for _, s in pairs(signals) do
			if s.isLeft == newSig.isLeft and ((first.isBackward and s.pos < newSig.pos) or (not first.isBackward and s.pos > newSig.pos)) then
				stops[#stops + 1] = s
			end
		end
		stops = sortedValues(stops, first.isBackward)
		if replace then
			first.remove = {}
			for entity, s in pairs(signals) do
				if entity ~= signalEntity and s.isLeft == newSig.isLeft and ((first.isBackward and s.pos < newSig.pos) or (not first.isBackward and s.pos > newSig.pos)) then
					first.remove[#first.remove + 1] = entity
				end
			end
		elseif #stops > 0 then
			finished, stopReason = true, "signal"
			first.endPos = first.isBackward and (first.length - stops[1].pos) or stops[1].pos
		end
	end

	local visited = { [edgeEntity] = true }
	while not finished do
		if #edgeList >= MAX_EDGES then stopReason = "edge limit" break end
		local last = edgeList[#edgeList]
		local node = last.isBackward and last.comp.node0 or last.comp.node1
		local connected = api.engine.system.streetSystem.getNodeTrackSegments(node) or {}
		local nextEdges = {}
		for _, e in ipairs(connected) do
			if e ~= last.entity then nextEdges[#nextEdges + 1] = e end
		end
		if #nextEdges ~= 1 then
			stopReason = #nextEdges == 0 and "track end" or "switch"
			break
		end
		local nextEdge = nextEdges[1]
		if visited[nextEdge] then stopReason = "loop" break end
		if isStation(nextEdge) then stopReason = "station" break end
		visited[nextEdge] = true
		local comp = api.engine.getComponent(nextEdge, api.type.ComponentType.BASE_EDGE)
		local allSignals, length = findAllSignalPos(nextEdge)
		local isBackward = comp.node1 == node
		local entry = {
			entity = nextEdge,
			comp = comp,
			isBackward = isBackward,
			startPos = last.endPos,
			endPos = last.endPos + length,
			length = length,
		}
		-- same travel direction as the placed signal: isLeft flips with the edge orientation
		local wantLeft = newSig.isLeft
		if isBackward ~= edgeList[1].isBackward then wantLeft = not wantLeft end
		if replace then
			entry.remove = {}
			for entity, s in pairs(allSignals) do
				if s.isLeft == wantLeft then entry.remove[#entry.remove + 1] = entity end
			end
		end
		for _, s in ipairs(replace and {} or sortedValues(allSignals, isBackward)) do
			if s.isLeft == wantLeft then
				entry.endPos = last.endPos + (isBackward and (length - s.pos) or s.pos)
				finished, stopReason = true, "signal"
				break
			end
		end
		edgeList[#edgeList + 1] = entry
	end

	local first = edgeList[1]
	local startAnchor = first.isBackward and (first.length - newSig.pos) or newSig.pos
	local lastPos = edgeList[#edgeList].endPos
	local sectionLength = math.max(0, lastPos - startAnchor)
	-- The configured distance is a minimum. Fit an integer number of equal
	-- intervals into the section so the signals are evenly distributed.
	local intervalCount = math.floor(sectionLength / distance + 1e-9)
	local signalCount = math.max(0, intervalCount - 1)
	local spacing = signalCount > 0 and (sectionLength / (signalCount + 1)) or 0
	local positions = {}
	for i = 1, signalCount do
		positions[#positions + 1] = startAnchor + i * spacing
	end
	local removeCount = 0
	for _, edge in ipairs(edgeList) do removeCount = removeCount + #(edge.remove or {}) end
	log(string.format("signal %d: %d m, replace %s, backward %s, walked %d edges (%.0f m), stop: %s, new signals: %d, removed: %d",
		signalEntity, distance, tostring(replace), tostring(backward), #edgeList, lastPos, tostring(stopReason), #positions, removeCount))

	local steps = {}
	for _, edge in ipairs(edgeList) do
		local here = {}
		for _, p in ipairs(positions) do
			if p > edge.startPos + 0.5 and p < edge.endPos - 0.5 then
				local rel = (p - edge.startPos) / edge.length
				if edge.isBackward then rel = 1 - rel end
				here[#here + 1] = rel
			end
		end
		if #here > 0 or (edge.remove and #edge.remove > 0) then
			-- side flag: same as the placed signal, flipped on reversed edges
			local left = newSig.isLeft
			if first.isBackward ~= edge.isBackward then left = not left end
			steps[#steps + 1] = { edge = edge.entity, positions = here, left = left, remove = edge.remove or {} }
		end
	end
	return steps
end

-- The placed signal's params for the new signals, with "Auto signals" off so
-- they do not start jobs of their own.
local function copyParams(params)
	if type(params) ~= "table" then return nil end
	local out = {}
	for k, v in pairs(params) do out[k] = v end
	out[ENABLED_KEY] = 1
	return out
end

-- SimpleStreetProposal.EdgeObject documents no params field, so try it: if the
-- engine takes it, the new signals look like the placed one; if not, they get
-- the defaults of their params (filled in by mod.script.lua).
local function setParams(sig, params)
	if params == nil then return false end
	return (pcall(function() sig.params = params end))
end

local function submit(signalEntity, steps)
	local eo = api.engine.getComponent(signalEntity, api.type.ComponentType.EDGE_OBJECT)
	local oneWay = isOneWay(signalEntity, eo)
	local player = api.engine.util.getPlayer()
	local params = copyParams(eo.params)
	local paramsTaken = nil

	local edgesToAdd, edgesToRemove, objectsToAdd, objectsToRemove = {}, {}, {}, {}
	local nextPlaceholder = -400000000
	for i, step in ipairs(steps) do
		local comp = api.engine.getComponent(step.edge, api.type.ComponentType.BASE_EDGE)
		if comp then
			local drop = {}
			for _, e in ipairs(step.remove) do
				drop[e] = true
				objectsToRemove[#objectsToRemove + 1] = e
			end
			local objects = {}
			for _, o in ipairs(comp.objects or {}) do
				if not drop[o[1]] then objects[#objects + 1] = { o[1], o[2] } end
			end
			local seg = api.type.SegmentAndEntity.new()
			seg.entity = -i
			seg.type = 1 -- track
			seg.comp = comp
			local owned = api.engine.getComponent(step.edge, api.type.ComponentType.PLAYER_OWNED)
			if owned then seg.playerOwned = owned end
			for _, rel in ipairs(step.positions) do
				objects[#objects + 1] = { nextPlaceholder, api.type.enum.EdgeObjectType.SIGNAL }
				nextPlaceholder = nextPlaceholder - 1
				local sig = api.type.SimpleStreetProposal.EdgeObject.new()
				sig.edgeEntity = seg.entity
				sig.param = rel
				sig.oneWay = oneWay
				sig.left = step.left
				sig.model = eo.edgeObjectConstruction
				sig.playerEntity = player
				local taken = setParams(sig, params)
				if paramsTaken == nil then paramsTaken = taken else paramsTaken = paramsTaken and taken end
				objectsToAdd[#objectsToAdd + 1] = sig
			end
			seg.comp.objects = objects
			edgesToAdd[#edgesToAdd + 1] = seg
			edgesToRemove[#edgesToRemove + 1] = step.edge
		end
	end
	if #objectsToAdd == 0 and #objectsToRemove == 0 then return end

	local proposal = api.type.SimpleProposal.new()
	proposal.streetProposal.edgesToRemove = edgesToRemove
	proposal.streetProposal.edgesToAdd = edgesToAdd
	proposal.streetProposal.edgeObjectsToAdd = objectsToAdd
	proposal.streetProposal.edgeObjectsToRemove = objectsToRemove
	local context = api.type.Context.new()
	context.player = player
	api.cmd.sendCommand(api.cmd.makeWorldBuildProposalCmd(proposal, context, false, true))
	log("sent " .. #objectsToAdd .. " new, " .. #objectsToRemove .. " removed signals (" .. tostring(eo.edgeObjectConstruction) .. ", one-way " .. tostring(oneWay) .. ", params set " .. tostring(paramsTaken) .. ")")
end

-- Engine side ---------------------------------------------------------------

local function getState(state)
	local s = state:get()
	if type(s) ~= "table" then s = {} end
	s.jobs = type(s.jobs) == "table" and s.jobs or {}
	s.nextId = s.nextId or 1
	return s
end

local function update(userParams, state, dt)
	local s = getState(state)
	if s.version ~= STATE_VERSION or not state:hasEventSubscriptions() then
		state:subscribeToNoEvents()
		state:subscribeToEvent("onPostBuildProposal")
		s.version = STATE_VERSION
		s.queue = nil -- left over from version 1
		state:set(s)
	end
end

local function onPostBuildProposal(param, s)
	local event = param and param[1]
	if not event or not event.proposal or not param[4] then return end
	local sp = event.proposal
	local removed = {}
	for _, seg in ipairs(sp.removedSegments or {}) do
		for _, o in ipairs(seg.comp and seg.comp.objects or {}) do removed[o[1]] = true end
	end
	local found = {}
	for _, seg in ipairs(sp.addedSegments or {}) do
		if seg.type == 1 and seg.comp and seg.comp.objects and #seg.comp.objects > 0 then
			local a = api.engine.system.streetSystem.getNodeTrackSegments(seg.comp.node0) or {}
			local b = api.engine.system.streetSystem.getNodeTrackSegments(seg.comp.node1) or {}
			for _, e in ipairs(a) do
				for _, f in ipairs(b) do
					if e == f then
						local comp = api.engine.getComponent(e, api.type.ComponentType.BASE_EDGE)
						for _, o in ipairs(comp and comp.objects or {}) do
							if o[2] == api.type.enum.EdgeObjectType.SIGNAL and not removed[o[1]] then
								found[o[1]] = true
							end
						end
					end
				end
			end
		end
	end
	for signal in pairs(found) do
		local eo = api.engine.getComponent(signal, api.type.ComponentType.EDGE_OBJECT)
		local distance = eo and distanceFromParams(eo.params)
		if distance then
			local replace = type(eo.params) == "table" and eo.params[REPLACE_KEY] == 2
			local backward = type(eo.params) == "table" and eo.params[DIRECTION_KEY] == 2
			s.jobs[#s.jobs + 1] = { id = s.nextId, signal = signal, distance = distance, replace = replace, backward = backward }
			log("job " .. s.nextId .. ": signal " .. signal .. ", " .. distance .. " m")
			s.nextId = s.nextId + 1
		end
	end
	while #s.jobs > MAX_JOBS do table.remove(s.jobs, 1) end
end

local function handleEvent(userParams, state, src, id, name, param)
	if name ~= "onPostBuildProposal" then return end
	local s = getState(state)
	local ok, err = pcall(onPostBuildProposal, param, s)
	if not ok then log("event error: " .. tostring(err)) end
	state:set(s)
end

-- GUI side ------------------------------------------------------------------

local function guiUpdate(userParams, state, guiState)
	local s = state:get()
	local jobs = type(s) == "table" and type(s.jobs) == "table" and s.jobs or {}
	local g = guiState:get()
	if type(g) ~= "table" or g.done == nil then
		-- first frame after loading: do not replay old jobs
		local newest = 0
		for _, job in ipairs(jobs) do newest = math.max(newest, job.id or 0) end
		guiState:set({ done = newest })
		return
	end
	local done = g.done
	for _, job in ipairs(jobs) do
		if (job.id or 0) > done then
			local ok, err = pcall(function()
				local steps, why = plan(job.signal, job.distance, job.replace, job.backward)
				if not steps then
					log("job " .. job.id .. " skipped: " .. tostring(why))
				elseif #steps > 0 then
					submit(job.signal, steps)
				end
			end)
			if not ok then log("job " .. job.id .. " failed: " .. tostring(err)) end
			done = job.id
		end
	end
	if done ~= g.done then guiState:set({ done = done }) end
end

local M = {
	update = update,
	handleEvent = handleEvent,
	guiUpdate = guiUpdate,
}

function data()
	return M
end

return M
