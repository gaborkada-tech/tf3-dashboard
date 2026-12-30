-- Lays the short pieces of track (or street) between the ends of the station's tracks and the throat tracks that start half a
-- meter beyond them (throat.LINK), once both are built. Used by the game script (links.script.tl), on the side of the user
-- interface, from where build commands may be sent.
--
-- Why not as part of the free tracks: a track of theirs that starts at the very end of a station track brings a
-- node of its own to that place, the game does not make the two nodes one within a single build, and refuses the
-- whole build ("Construction Not Possible", game test of 2026-10-09). A piece laid afterwards uses the station's
-- own end node, as a track laid there by hand does.
--
-- The way of adding track between nodes that exist is that of the mod "Parallel Tracks" (parallel_tracks_1), which
-- has it from the base game's mission/tasks/auto_builder/track_builder.tl.

local links = { }

-- how close a track node has to be to count as lying at a place: along the ground and in height
local REACH = 0.2
local HEIGHT_REACH = 1.0
-- how far around a place to look for tracks (the search goes by a track's middle)
local SEARCH_RADIUS = 150.0

-- The nodes at a place, and for each the pieces of track or street that end there.
function links.nodesAt(position)
	local nodes, seen = { }, { }
	local edges = api.engine.util.octree.findEntitiesInCircle(api.type.Vec2f.new(position[1], position[2]), SEARCH_RADIUS, api.type.ComponentType.BASE_EDGE)
	for _, entity in ipairs(edges) do
		local edge = api.engine.getComponent(entity, api.type.ComponentType.BASE_EDGE)
		if edge ~= nil then
			for _, node in ipairs({ edge.node0, edge.node1 }) do
				if not seen[node] then
					seen[node] = true
					local baseNode = api.engine.getComponent(node, api.type.ComponentType.BASE_NODE)
					if baseNode ~= nil then
						local dx, dy, dz = baseNode.position.x - position[1], baseNode.position.y - position[2], baseNode.position.z - position[3]
						if math.sqrt(dx * dx + dy * dy) < REACH and math.abs(dz) < HEIGHT_REACH then
							nodes[#nodes + 1] = {
								entity = node,
								position = baseNode.position,
								-- (the pieces of track or street that end there)
								tracks = api.engine.system.streetSystem.getNodeSegments(node) or { },
							}
						end
					end
				end
			end
		end
	end
	return nodes
end

-- Whether the tracks at both ends of every link are there.
function links.ready(list)
	for i = 1, #list do
		if #links.nodesAt(list[i].from) == 0 or #links.nodesAt(list[i].to) == 0 then
			return false
		end
	end
	return true
end

-- The kind of track or street of a new piece, taken from a piece that is there (as Parallel Tracks does it: lanes
-- and style come from the template, not from the piece).
local function copyTrackType(dst, src)
	dst.type = src.type
	dst.typeIndex = src.typeIndex
	dst.roadType = src.roadType or api.type.enum.RoadType.TRACK
	dst.distance = (src.distance and src.distance > 0) and src.distance or 5
	local ok, template = pcall(function()
		return api.res.streetTemplateRep.get(api.res.streetTemplateRep.find(src.roadTemplate))
	end)
	if ok and template then
		dst.laneConfigs = template.laneConfigs
		dst.roadTemplate = src.roadTemplate
		dst.roadStyle = template.streetStyle
		pcall(function()
			if template.trackDistance and template.trackDistance > 0 then
				dst.distance = template.trackDistance
			end
		end)
	else
		dst.laneConfigs = src.laneConfigs
		dst.roadTemplate = src.roadTemplate
		dst.roadStyle = src.roadStyle
	end
	pcall(function() dst.edgeDecorations = src.edgeDecorations end)
end

-- Lays the pieces { from, to } (places in the world). `done(sent, missing, success)` is called when the game has
-- answered: how many pieces were sent, how many found no node at one of their ends, whether the game built them.
function links.lay(list, done)
	local player = api.engine.util.getPlayer()
	local edgesToAdd = { }
	local missing = 0
	for i = 1, #list do
		local from, to = links.nodesAt(list[i].from)[1], links.nodesAt(list[i].to)[1]
		-- the kind of track is that of the free track the piece leads to
		-- (the kind of track or street of the piece: that of the piece at its `to` end, or with typeAt "from" of the
		-- one at its `from` end)
		local typed = list[i].typeAt == "from" and from or to
		local source = typed and typed.tracks[1]
		local sourceEdge = source and api.engine.getComponent(source, api.type.ComponentType.BASE_EDGE)
		if from == nil or to == nil or sourceEdge == nil then
			missing = missing + 1
		else
			local segment = api.type.SegmentAndEntity.new()
			segment.entity = -1 - #edgesToAdd
			-- (0 street, 1 track: the same as the piece it leads to)
			local isStreet = sourceEdge.roadType == api.type.enum.RoadType.STREET
			segment.type = isStreet and 0 or 1
			local p0, p1 = from.position, to.position
			segment.comp.node0 = from.entity
			segment.comp.node1 = to.entity
			segment.comp.position0 = api.type.Vec3f.new(p0.x, p0.y, p0.z)
			segment.comp.position1 = api.type.Vec3f.new(p1.x, p1.y, p1.z)
			segment.comp.tangent0 = api.type.Vec3f.new(p1.x - p0.x, p1.y - p0.y, p1.z - p0.z)
			segment.comp.tangent1 = api.type.Vec3f.new(p1.x - p0.x, p1.y - p0.y, p1.z - p0.z)
			copyTrackType(segment.comp, sourceEdge)
			local owned = api.engine.getComponent(source, api.type.ComponentType.PLAYER_OWNED)
			if owned then
				segment.playerOwned = owned
			end
			edgesToAdd[#edgesToAdd + 1] = segment
		end
	end
	if #edgesToAdd == 0 then
		done(0, missing, false)
		return
	end

	local proposal = api.type.SimpleProposal.new()
	proposal.streetProposal.edgesToAdd = edgesToAdd
	local context = api.type.Context.new()
	context.player = player
	-- (as the track tool: level the ground under the tracks and lay the ballast)
	context.checkTerrainAlignment = true
	local sent = #edgesToAdd
	api.cmd.sendCommand(api.cmd.makeWorldBuildProposalCmd(proposal, context, false, true), function(_data, success)
		done(sent, missing, success)
	end)
end

-- Joining by the throat's first piece. The game may place the station and its throats at slightly different heights
-- (the game has refused every link piece for "Too Much Incline", now and then, by where the station was placed),
-- and a step of a few centimeters is too steep over a link piece's half meter. So the throat track's first piece is
-- replaced by one from the station's own track end to the far end of it, of the same shape: the step spreads over
-- the whole piece, and no link piece is needed. Where that cannot be, a link piece as before. Nothing else is
-- removed: only that one piece and its open end node, in one build with the new pieces.
--
-- The way of replacing a piece next to a node with lane connections (switches) is that of the mod "Move It"
-- (move_it, buildNodeSlopeProposal): the far node's lane connections are given anew with the new piece in place of
-- the old one, or the game fails.

-- how short the throat's first piece may be to be replaced (the throats begin with 5 m of straight track,
-- throat.lua END_STUB; the game may have joined it with the track beyond)
local MIN_FIRST = 2.0
-- how far from the line of the link the first piece may set out (sine of the angle)
local STRAIGHT = 0.002
-- how much tighter than the old piece the new one may curve anywhere (a share of the old one's tightest radius:
-- what sampling the curves misses)
local RADIUS_SLACK = 0.001

-- The tightest radius of the curve with the control points { x, y } p0, c1, c2, p1 (along the ground; math.huge if
-- straight).
local function tightest(p0, c1, c2, p1)
	local best = 0
	local steps = 64
	for i = 0, steps do
		local t = i / steps
		local u = 1 - t
		local dx = 3 * (u * u * (c1[1] - p0[1]) + 2 * u * t * (c2[1] - c1[1]) + t * t * (p1[1] - c2[1]))
		local dy = 3 * (u * u * (c1[2] - p0[2]) + 2 * u * t * (c2[2] - c1[2]) + t * t * (p1[2] - c2[2]))
		local ex = 6 * (u * (c2[1] - 2 * c1[1] + p0[1]) + t * (p1[1] - 2 * c2[1] + c1[1]))
		local ey = 6 * (u * (c2[2] - 2 * c1[2] + p0[2]) + t * (p1[2] - 2 * c2[2] + c1[2]))
		local speed = math.sqrt(dx * dx + dy * dy)
		if speed > 1e-6 then
			best = math.max(best, math.abs(dx * ey - dy * ex) / speed ^ 3)
		end
	end
	return best > 1e-9 and 1 / best or math.huge
end

-- The throat's first piece at the throat end `to` (from nodesAt) of a link from `from`, if it sets out in the line
-- of the link and can be replaced by one from `from` of the same shape: { entity, edge, far = the node at its other
-- end, open = its node at the throat end, points = the new piece's control points { x, y, z } p0, c1, c2, p1 }.
-- Else nil and why not, for the log.
local function firstPiece(from, to)
	if #to.tracks ~= 1 then
		return nil, "shared end"
	end
	local entity = to.tracks[1]
	local edge = api.engine.getComponent(entity, api.type.ComponentType.BASE_EDGE)
	if edge == nil or edge.type ~= api.type.enum.BaseEdgeType.NORMAL then
		-- (a bridge or tunnel piece is left as it is)
		return nil, "bridge or tunnel"
	end
	local far = edge.node0 == to.entity and edge.node1 or edge.node0
	local farNode = api.engine.getComponent(far, api.type.ComponentType.BASE_NODE)
	if farNode == nil then
		return nil, "no far node"
	end
	-- the old piece from the throat end: its tangents, pointing away from the station
	local t0, t1
	if edge.node0 == to.entity then
		t0, t1 = edge.tangent0, edge.tangent1
	else
		t0 = api.type.Vec3f.new(-edge.tangent1.x, -edge.tangent1.y, -edge.tangent1.z)
		t1 = api.type.Vec3f.new(-edge.tangent0.x, -edge.tangent0.y, -edge.tangent0.z)
	end
	local p, q, s = to.position, farNode.position, from.position
	local length = math.sqrt((q.x - p.x) ^ 2 + (q.y - p.y) ^ 2)
	local lx, ly = p.x - s.x, p.y - s.y
	local link = math.sqrt(lx * lx + ly * ly)
	local m0 = math.sqrt(t0.x * t0.x + t0.y * t0.y)
	if length < MIN_FIRST or link < 1e-3 or m0 < 1e-6 then
		return nil, string.format("%.1f m long", length)
	end
	local ux, uy = t0.x / m0, t0.y / m0
	if math.abs(ux * ly / link - uy * lx / link) > STRAIGHT or ux * lx + uy * ly < 0 then
		return nil, "out of line"
	end
	-- The same curve, but from the station track's end: its control points but the first, which moves back along
	-- the line by the link's length (on a straight piece, all of it simply longer). Level at both ends, as the
	-- tracks it joins: a piece with the slope of its chord at its ends meets a level switch at its far end with a
	-- kink, and the game refused that ("Construction Not Possible") for a step of 10 cm. The step is taken in the
	-- middle.
	local c1 = { p.x + t0.x / 3, p.y + t0.y / 3, s.z }
	local c2 = { q.x - t1.x / 3, q.y - t1.y / 3, q.z - t1.z / 3 }
	local p0, p1 = { s.x, s.y, s.z }, { q.x, q.y, q.z }
	-- not tighter anywhere than the old piece
	local old = tightest({ p.x, p.y }, { p.x + t0.x / 3, p.y + t0.y / 3 }, c2, p1)
	local new = tightest(p0, c1, c2, p1)
	if new < old * (1 - RADIUS_SLACK) then
		return nil, string.format("would curve tighter, %.0f m for %.0f m", new, old)
	end
	return { entity = entity, edge = edge, far = far, open = to.entity, points = { p0, c1, c2, p1 } }
end

-- The heights at the links, for the log: the station's track ends, the throat's, the step between, and the station's
-- own height (that of its construction). `throatHeight`: the height the throats' construction was placed at.
local function heightsText(list, throatHeight)
	local lowS, highS, lowT, highT, lowD, highD = math.huge, -math.huge, math.huge, -math.huge, math.huge, -math.huge
	local station = nil
	for i = 1, #list do
		local from, to = links.nodesAt(list[i].from)[1], links.nodesAt(list[i].to)[1]
		if from ~= nil and to ~= nil then
			local a, b = from.position.z, to.position.z
			lowS, highS = math.min(lowS, a), math.max(highS, a)
			lowT, highT = math.min(lowT, b), math.max(highT, b)
			lowD, highD = math.min(lowD, b - a), math.max(highD, b - a)
			if station == nil then
				pcall(function()
					local system = api.engine.system.streetConnectorSystem
					local con = system.getConstructionEntityForNode(from.entity)
					-- (that is for a construction's frozen nodes; else by the station's track piece)
					if (con == nil or con < 0) and from.tracks[1] then
						con = system.getConstructionEntityForEdge(from.tracks[1])
					end
					local c = con and con >= 0 and api.engine.getComponent(con, api.type.ComponentType.CONSTRUCTION)
					if c then
						station = c.transf:transformPosition(api.type.Vec3f.new(0, 0, 0)).z
					end
				end)
			end
		end
	end
	if lowS == math.huge then
		return "heights not found"
	end
	return string.format("heights: station track ends %.3f..%.3f, throat ends %.3f..%.3f, step %+.3f..%+.3f; station at %s, throats placed at %s",
		lowS, highS, lowT, highT, lowD, highD, station and string.format("%.3f", station) or "?",
		throatHeight and string.format("%.3f", throatHeight) or "?")
end

-- The build that replaces the first pieces `items` ({ from, first } each) by pieces from the station track's end.
-- (No two of `items` have a piece or a node in common, links.join; but two may end at the same switch.)
local function replacement(items)
	local edgesToAdd, edgesToRemove, nodesToRemove = { }, { }, { }
	local newOf, farNodes, farSeen = { }, { }, { }
	for i = 1, #items do
		local from, first = items[i].from, items[i].first
		local segment = api.type.SegmentAndEntity.new()
		segment.entity = -i
		segment.type = 1
		local p0, c1, c2, p1 = first.points[1], first.points[2], first.points[3], first.points[4]
		segment.comp.node0 = from.entity
		segment.comp.node1 = first.far
		segment.comp.position0 = api.type.Vec3f.new(p0[1], p0[2], p0[3])
		segment.comp.position1 = api.type.Vec3f.new(p1[1], p1[2], p1[3])
		segment.comp.tangent0 = api.type.Vec3f.new(3 * (c1[1] - p0[1]), 3 * (c1[2] - p0[2]), 3 * (c1[3] - p0[3]))
		segment.comp.tangent1 = api.type.Vec3f.new(3 * (p1[1] - c2[1]), 3 * (p1[2] - c2[2]), 3 * (p1[3] - c2[3]))
		copyTrackType(segment.comp, first.edge)
		local owned = api.engine.getComponent(first.entity, api.type.ComponentType.PLAYER_OWNED)
		if owned then
			segment.playerOwned = owned
		end
		edgesToAdd[#edgesToAdd + 1] = segment
		edgesToRemove[#edgesToRemove + 1] = first.entity
		newOf[first.entity] = segment.entity
		-- (its lane connections go with the node)
		nodesToRemove[#nodesToRemove + 1] = first.open
		if not farSeen[first.far] then
			farSeen[first.far] = true
			farNodes[#farNodes + 1] = first.far
		end
	end
	-- The far nodes' lane connections, with the new pieces in place of the old: once for each node, with all the
	-- pieces replaced there (the game failed an assertion and closed when a node's were removed twice in one build).
	local configsToAdd, configsToRemove = { }, { }
	for _, far in ipairs(farNodes) do
		local config = api.engine.getComponent(far, api.type.ComponentType.BASE_NODE_CONFIG)
		if config ~= nil then
			local entry = api.type.BaseNodeLaneConnectionAndEntity.new()
			entry.entity = far
			entry.comp = config
			local connections = { }
			for k = 1, #config.laneConnections do
				local c = config.laneConnections[k]
				c.segment0 = newOf[c.segment0] or c.segment0
				c.segment1 = newOf[c.segment1] or c.segment1
				connections[#connections + 1] = c
			end
			entry.comp.laneConnections = connections
			configsToRemove[#configsToRemove + 1] = far
			configsToAdd[#configsToAdd + 1] = entry
		end
	end
	local proposal = api.type.SimpleProposal.new()
	proposal.streetProposal.edgesToAdd = edgesToAdd
	proposal.streetProposal.edgesToRemove = edgesToRemove
	proposal.streetProposal.nodesToRemove = nodesToRemove
	if #configsToAdd > 0 then
		proposal.streetProposal.nodeConfigsToAdd = configsToAdd
		proposal.streetProposal.nodeConfigsToRemove = configsToRemove
	end
	return proposal
end

local function send(proposal, answer)
	local context = api.type.Context.new()
	context.player = api.engine.util.getPlayer()
	-- (as the track tool: level the ground under the tracks and lay the ballast)
	context.checkTerrainAlignment = true
	api.cmd.sendCommand(api.cmd.makeWorldBuildProposalCmd(proposal, context, false, true), function(_data, success)
		answer(success)
	end)
end

-- Joins the throats to the station: each throat track's first piece replaced by one from the station track's end
-- where it can be, else a link piece (links.lay). `done(sent, missing, success, replaced, heights)` is called when the
-- game has answered: as links.lay, plus how many first pieces were replaced and the heights at the links (and the
-- joins the game refused, for the log).
--
-- All in one build first. If the game refuses that, each join by itself: its first piece, and if the game refuses
-- that too, a link piece. One join the game does not accept then costs only itself.
function links.join(list, throatHeight, done)
	local heights = heightsText(list, throatHeight)
	local items, plain, why = { }, { }, { }
	local used, nearSwitch = { }, { }
	local missing = 0
	for i = 1, #list do
		local from, to = links.nodesAt(list[i].from)[1], links.nodesAt(list[i].to)[1]
		if from == nil or to == nil then
			missing = missing + 1
		else
			local first, reason = firstPiece(from, to)
			-- (one join to a piece and its nodes: a piece of track from one throat end to another would be
			-- replaced from both, and a node removed twice)
			if first ~= nil and (used[first.entity] or used[first.open] or used[first.far] or used[from.entity]
					or nearSwitch[first.open] or nearSwitch[from.entity]) then
				first, reason = nil, "shared with another join"
			end
			if first ~= nil then
				used[first.entity], used[first.open], used[from.entity] = true, true, true
				-- (a far node may be the far node of other joins too, but not an end of one)
				nearSwitch[first.far] = true
			end
			if first == nil then
				plain[#plain + 1] = list[i]
				why[#why + 1] = reason
			else
				items[#items + 1] = { from = from, first = first, link = list[i] }
			end
		end
	end
	-- (for the log: why the link pieces)
	heights = heights .. string.format("; %d first pieces to replace, %d link pieces", #items, #plain)
	if #why > 0 then
		heights = heights .. " (first piece " .. table.concat(why, ", ") .. ")"
	end
	if #items == 0 then
		links.lay(list, function(sent, missingToo, success)
			done(sent, missingToo, success, 0, heights)
		end)
		return
	end

	-- `joined`: how many of `items` were joined, by either way
	local function finish(replaced, joined, notes)
		local text = heights .. (#notes > 0 and "; " .. table.concat(notes, "; ") or "")
		if #plain == 0 then
			done(#items, missing, joined == #items, replaced, text)
			return
		end
		links.lay(plain, function(sent, missingToo, successToo)
			done(#items + sent, missing + missingToo, successToo and joined == #items, replaced, text)
		end)
	end

	send(replacement(items), function(success)
		if success then
			finish(#items, #items, { })
			return
		end
		local replaced, laid, notes = 0, 0, { "in one build REFUSED" }
		local function nextItem(i)
			if i > #items then
				notes[#notes + 1] = string.format("one by one %d by first piece, %d by link piece", replaced, laid)
				finish(replaced, replaced + laid, notes)
				return
			end
			local item = items[i]
			send(replacement({ item }), function(alone)
				if alone then
					replaced = replaced + 1
					nextItem(i + 1)
					return
				end
				local p, q = item.first.points[1], item.first.points[4]
				links.lay({ item.link }, function(_sent, _missing, linked)
					notes[#notes + 1] = string.format("first piece of %.1f m at (%.1f, %.1f) REFUSED, link piece %s",
						math.sqrt((q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2), p[1], p[2], linked and "laid" or "REFUSED too")
					if linked then
						laid = laid + 1
					end
					nextItem(i + 1)
				end)
			end)
		end
		nextItem(1)
	end)
end

-- Moving the throats to the station's height. The station and its passthrough tracks and throats are two
-- constructions, and the game places each by itself: the tracks at the height of the ground under the mouse, the
-- station at its own, which near a street with snapping held off can lie up to some decimeters lower or higher.
-- So once both are built, the tracks are moved to the station's height, in one build, before the joins are made.
-- Only the tracks this build made: the nodes found where the tracks construction puts its nodes, and no piece that
-- leads anywhere else; else nothing is moved (and the joins take the step, links.join).
--
-- The way of moving nodes with their pieces and lane connections is that of the mod "Move It" (move_it,
-- buildMultiNodeMoveProposal): every node and piece replaced, and each node's lane connections given anew once,
-- with the new nodes and pieces.

-- the least step that is moved away (smaller ones the joins take)
local LEVEL_MIN = 0.01
-- how near a node has to be to a place of the tracks construction's nodes, along the ground and in height
local LEVEL_REACH = 0.05

-- The places { x, y, z } of the nodes of the tracks of a station of this mod, in the tracks' own coordinates, as
-- their construction makes them (station.script.lua, tracksOf).
function links.trackNodes(kind, params)
	local load = ug_require or require
	local layout = load("advanced_station_builder::/stations/advanced_station_builder/layout.lua")
	local throat = load("advanced_station_builder::/stations/advanced_station_builder/throat.lua")
	local plan = layout.plan(kind, params)
	local edges = layout.edges(plan)
	local throatEdges, made = throat.ofStation(plan, params)
	for _, e in ipairs(throatEdges) do
		edges[#edges + 1] = e
	end
	local signals = { }
	for _, m in ipairs(made) do
		for _, signal in ipairs(m.signals) do
			signals[#signals + 1] = signal.position
		end
	end
	if #edges == 0 then
		return { }
	end
	for _, e in ipairs(edges) do
		local p = e[1]
		e[1] = { tonumber(string.format("%.5f", p[1])) + 0.0, tonumber(string.format("%.5f", p[2])) + 0.0, tonumber(string.format("%.5f", p[3])) + 0.0 }
	end
	edges = throat.joinPassthrough(plan, edges, signals)
	local points = { }
	for _, e in ipairs(edges) do
		points[#points + 1] = { e[1][1], e[1][2], e[1][3] }
	end
	return points
end

-- Moves the tracks whose nodes lie at `expected` (places { x, y, z } in the world, as built) by `-step` in height, in
-- one build. `done(moved, text)` is called when that is done or not needed: how many pieces of track were moved (0
-- when none) and a line for the log.
function links.level(expected, step, done)
	if math.abs(step) < LEVEL_MIN then
		done(0, string.format("tracks at the station's height (step %+.3f)", step))
		return
	end
	if #expected == 0 then
		done(0, "no tracks to move to the station's height")
		return
	end
	-- the places, by the square meter
	local cells = { }
	local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
	for _, p in ipairs(expected) do
		local key = math.floor(p[1]) .. ":" .. math.floor(p[2])
		cells[key] = cells[key] or { }
		table.insert(cells[key], p)
		x0, y0, x1, y1 = math.min(x0, p[1]), math.min(y0, p[2]), math.max(x1, p[1]), math.max(y1, p[2])
	end
	local function isExpected(position)
		local cx, cy = math.floor(position.x), math.floor(position.y)
		for dx = -1, 1 do
			for dy = -1, 1 do
				for _, p in ipairs(cells[(cx + dx) .. ":" .. (cy + dy)] or { }) do
					if (p[1] - position.x) ^ 2 + (p[2] - position.y) ^ 2 < LEVEL_REACH ^ 2 and math.abs(p[3] - position.z) < LEVEL_REACH then
						return true
					end
				end
			end
		end
		return false
	end
	-- the nodes there (one search over all of them)
	local ours, nodes = { }, { }
	local radius = math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2) / 2 + 10
	local found = api.engine.util.octree.findEntitiesInCircle(api.type.Vec2f.new((x0 + x1) / 2, (y0 + y1) / 2), radius,
		api.type.ComponentType.BASE_EDGE)
	for _, entity in ipairs(found) do
		local edge = api.engine.getComponent(entity, api.type.ComponentType.BASE_EDGE)
		if edge ~= nil then
			for _, node in ipairs({ edge.node0, edge.node1 }) do
				if ours[node] == nil then
					local baseNode = api.engine.getComponent(node, api.type.ComponentType.BASE_NODE)
					ours[node] = baseNode ~= nil and isExpected(baseNode.position)
					if ours[node] then
						nodes[#nodes + 1] = node
					end
				end
			end
		end
	end
	-- the pieces at those nodes: all of them only between those nodes, track, and bare
	local pieces, seen = { }, { }
	for _, node in ipairs(nodes) do
		for _, entity in ipairs(api.engine.system.streetSystem.getNodeSegments(node) or { }) do
			if not seen[entity] then
				seen[entity] = true
				local edge = api.engine.getComponent(entity, api.type.ComponentType.BASE_EDGE)
				local other = edge and (edge.node0 == node and edge.node1 or edge.node0)
				local why = nil
				if edge == nil or not ours[other] then
					why = "a piece leads to other track"
				elseif api.engine.getComponent(entity, api.type.ComponentType.BASE_EDGE_STREET) ~= nil then
					why = "a piece is street"
				elseif #(edge.objects or { }) > 0 then
					why = "a piece carries signals or other objects"
				end
				if why ~= nil then
					local p = api.engine.getComponent(node, api.type.ComponentType.BASE_NODE).position
					done(0, string.format("tracks NOT moved to the station's height (step %+.3f): %s, at (%.1f, %.1f)",
						step, why, p.x, p.y))
					return
				end
				pieces[#pieces + 1] = entity
			end
		end
	end
	if #pieces == 0 then
		done(0, string.format("tracks NOT moved to the station's height (step %+.3f): none found", step))
		return
	end

	local nextId = -1
	local newOf = { }
	local function mapId(entity)
		newOf[entity] = nextId
		nextId = nextId - 1
		return newOf[entity]
	end
	local nodesToAdd, edgesToAdd, configsToAdd, configsToRemove = { }, { }, { }, { }
	for _, node in ipairs(nodes) do
		local comp = api.engine.getComponent(node, api.type.ComponentType.BASE_NODE)
		local added = api.type.NodeAndEntity.new()
		added.entity = mapId(node)
		added.comp = comp
		added.comp.position = api.type.Vec3f.new(comp.position.x, comp.position.y, comp.position.z - step)
		nodesToAdd[#nodesToAdd + 1] = added
	end
	for _, entity in ipairs(pieces) do
		local edge = api.engine.getComponent(entity, api.type.ComponentType.BASE_EDGE)
		local segment = api.type.SegmentAndEntity.new()
		segment.entity = mapId(entity)
		segment.type = 1
		segment.comp = edge
		segment.comp.node0 = newOf[edge.node0]
		segment.comp.node1 = newOf[edge.node1]
		local p0, p1 = edge.position0, edge.position1
		segment.comp.position0 = api.type.Vec3f.new(p0.x, p0.y, p0.z - step)
		segment.comp.position1 = api.type.Vec3f.new(p1.x, p1.y, p1.z - step)
		local owned = api.engine.getComponent(entity, api.type.ComponentType.PLAYER_OWNED)
		if owned then
			segment.playerOwned = owned
		end
		edgesToAdd[#edgesToAdd + 1] = segment
	end
	-- each node's lane connections once, with the new pieces
	for _, node in ipairs(nodes) do
		local config = api.engine.getComponent(node, api.type.ComponentType.BASE_NODE_CONFIG)
		if config ~= nil then
			configsToRemove[#configsToRemove + 1] = node
			local entry = api.type.BaseNodeLaneConnectionAndEntity.new()
			entry.entity = newOf[node]
			entry.comp = config
			local connections = { }
			for k = 1, #config.laneConnections do
				local c = config.laneConnections[k]
				c.segment0 = newOf[c.segment0] or c.segment0
				c.segment1 = newOf[c.segment1] or c.segment1
				connections[#connections + 1] = c
			end
			entry.comp.laneConnections = connections
			local crosswalks = { }
			for k = 1, #(config.crosswalks or { }) do
				crosswalks[#crosswalks + 1] = newOf[config.crosswalks[k]] or config.crosswalks[k]
			end
			entry.comp.crosswalks = crosswalks
			configsToAdd[#configsToAdd + 1] = entry
		end
	end
	local proposal = api.type.SimpleProposal.new()
	proposal.streetProposal.nodesToAdd = nodesToAdd
	proposal.streetProposal.nodesToRemove = nodes
	proposal.streetProposal.edgesToAdd = edgesToAdd
	proposal.streetProposal.edgesToRemove = pieces
	if #configsToAdd > 0 then
		proposal.streetProposal.nodeConfigsToAdd = configsToAdd
		proposal.streetProposal.nodeConfigsToRemove = configsToRemove
	end
	send(proposal, function(success)
		done(success and #pieces or 0, string.format("tracks %s to the station's height (step %+.3f): %d pieces, %d nodes",
			success and "moved" or "REFUSED moving", step, #pieces, #nodes))
	end)
end

-- the setting that keeps a station of this mod from snapping while it is placed (mod.script.lua)
links.MARKER = "advancedStationBuilder"

-- The stations among `entities` that were built with the marker.
function links.markedStations(entities)
	local stations = { }
	for _, entity in ipairs(entities or { }) do
		local con = api.engine.getComponent(entity, api.type.ComponentType.CONSTRUCTION)
		if con ~= nil and tostring(con.fileName):find("modular_station.con", 1, true)
			and con.params ~= nil and con.params[links.MARKER] == 1 then
			stations[#stations + 1] = entity
		end
	end
	return stations
end

-- Builds the stations (entities) anew without the marker: the station is the same, but now with the snap nodes of
-- the game's own station at its open track ends, so that tracks can be joined to them by hand. As the game upgrades
-- a construction (mission_framework_util_entity.upgradeConstruction): removed and added in one build, the old
-- entity mapped to the new one. `done(count, success, answer)` is called when the game has answered.
function links.unmark(stations, done)
	local proposal = api.type.SimpleProposal.new()
	local toAdd, toRemove, old2new = { }, { }, { }
	for _, entity in ipairs(stations) do
		local con = api.engine.getComponent(entity, api.type.ComponentType.CONSTRUCTION)
		if con ~= nil then
			local params = { }
			for k, v in pairs(con.params) do
				if k ~= links.MARKER then
					params[k] = v
				end
			end
			local c = api.type.SimpleProposal.ConstructionEntity.new()
			c.fileName = con.fileName
			c.transf = con.transf
			c.params = params
			c.name = api.engine.util.getEntityName(entity)
			c.playerEntity = api.engine.util.getPlayer()
			old2new[entity] = #toAdd
			toAdd[#toAdd + 1] = c
			toRemove[#toRemove + 1] = entity
		end
	end
	if #toAdd == 0 then
		done(0, false)
		return
	end
	proposal.constructionsToAdd = toAdd
	proposal.constructionsToRemove = toRemove
	proposal.old2new = old2new
	local count = #toAdd
	api.cmd.sendCommand(api.cmd.makeWorldBuildProposalCmd(proposal, nil, true, false), function(answer, success)
		done(count, success, answer)
	end)
end

return links
