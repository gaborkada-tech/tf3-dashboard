-- A copy of signals.lua of Advanced Track Patterns, so that this mod does not need that one. Changes belong in both.
-- (Used by links.script.tl for the signals of the throats, throat.signalsOf.)
--
-- Puts the signals of a layout on its tracks once they are built. Used by the game script, on the
-- side of the user interface, from where build commands may be sent.
--
-- Why not as part of the layout: a construction names the track of a signal by the number of its edge, and the game
-- joins and cuts the edges of free track (which the layouts' tracks are, so that they are the player's own and stay
-- when the mod is removed); and a construction cannot make a signal one-way. Here each signal is found by the place
-- it stands at, on whatever pieces of track the game has made, and it is the base game's own signal: nothing of it
-- belongs to the mod.
--
-- The way of adding a signal to a track by script (replace the piece of track by a copy that carries the signal)
-- is that of the mod "Auto Signals" (auto_signals_1), which has it from the Transport Fever 2 mod AutoSig.

local signals = { }

-- how close a track has to pass to the place of a signal: along the ground and in height
local REACH = 1.5
local HEIGHT_REACH = 1.5
-- how far around the place to look for tracks: the search goes by where a track has its middle
local SEARCH_RADIUS = 200.0
-- where the game's signal tool snaps to at the open end of a track, and how near to that a signal has to be meant
local SNAP = 5.0
local SNAP_REACH = 2.0
-- ... and how far from the place meant the snap point may lie to be taken for it
local SNAP_TRUE = 0.5
-- how close to a joint a signal may stand, along the track (the game refused one 0.1 m from a joint; its own
-- signal tool sets them 0.8 m from the joint of a curved piece and 1 m from that of a straight one)
local END_CLEAR = 0.9

local function hermite(p0, t0, p1, t1, t)
	local h00, h10 = 2 * t * t * t - 3 * t * t + 1, t * t * t - 2 * t * t + t
	local h01, h11 = -2 * t * t * t + 3 * t * t, t * t * t - t * t
	return h00 * p0.x + h10 * t0.x + h01 * p1.x + h11 * t1.x,
		h00 * p0.y + h10 * t0.y + h01 * p1.y + h11 * t1.y,
		h00 * p0.z + h10 * t0.z + h01 * p1.z + h11 * t1.z
end

local function isTrack(entity, comp)
	local segments = api.engine.system.streetSystem.getNodeTrackSegments(comp.node0) or { }
	for i = 1, #segments do
		if segments[i] == entity then
			return true
		end
	end
	return false
end

-- The piece of track that passes the place { x, y, z }: its entity, how far along it the place lies (0 to 1 of its
-- length), and whether a train with the heading { x, y, z } runs the way the piece does. nil if there is none.
function signals.locate(position, heading)
	local edges = api.engine.util.octree.findEntitiesInCircle(api.type.Vec2f.new(position[1], position[2]), SEARCH_RADIUS, api.type.ComponentType.BASE_EDGE)
	local best, bestEntity, bestAt, bestAlong, bestLength = REACH, nil, 0, true, 0
	for __, entity in ipairs(edges) do
		local comp = api.engine.getComponent(entity, api.type.ComponentType.BASE_EDGE)
		if comp ~= nil and isTrack(entity, comp) then
			local p0, p1, t0, t1 = comp.position0, comp.position1, comp.tangent0, comp.tangent1
			local chord = math.sqrt((p1.x - p0.x) ^ 2 + (p1.y - p0.y) ^ 2)
			local steps = math.max(16, math.ceil(chord / 0.1))
			local length, lx, ly, lz = 0, p0.x, p0.y, p0.z
			local nearest, nearestAt, nearestLength, nx, ny = math.huge, 0, 0, 1, 0
			local runs = { }
			for i = 0, steps do
				local x, y, z = hermite(p0, t0, p1, t1, i / steps)
				local step = math.sqrt((x - lx) ^ 2 + (y - ly) ^ 2 + (z - lz) ^ 2)
				length = length + step
				runs[i] = length
				local flat = math.sqrt((x - position[1]) ^ 2 + (y - position[2]) ^ 2)
				if flat < nearest and math.abs(z - position[3]) < HEIGHT_REACH then
					nearest, nearestAt, nearestLength = flat, i / steps, length
					if step > 0 then
						nx, ny = x - lx, y - ly
					end
				end
				lx, ly, lz = x, y, z
			end
			if nearest < best and length > 0 then
				best, bestEntity, bestLength = nearest, entity, length
				-- (The place along a piece of track is the parameter of its curve, not a share of its length:
				-- signals placed by share of length stood up to some meters off on curved pieces.)
				-- (And not on a joint: END_CLEAR from it at least, along the track. Measured as a share of the
				-- piece's length instead, that came out over 1.2 m on a piece whose curve does not run evenly.)
				bestAt = nearestAt
				local clear = math.min(END_CLEAR, length / 2)
				if nearestLength < clear or nearestLength > length - clear then
					local want = nearestLength < clear and clear or length - clear
					for i = 0, steps do
						if runs[i] >= want then
							bestAt = i / steps
							break
						end
					end
				end
				-- A signal meant for the end of a track goes exactly where the game's own signal tool snaps to
				-- there: SNAP meters from the open end, counted the game's way, as that share of the piece's
				-- length. (Signals set by hand, read from the log: 0.061 of 81.7 m,
				-- 0.877 of 41.3 m, 0.5 of 10 m. On a curved piece that is not the same place as 5 m of track.)
				if length > 2 * SNAP then
					local open0 = #(api.engine.system.streetSystem.getNodeTrackSegments(comp.node0) or { }) == 1
					local open1 = #(api.engine.system.streetSystem.getNodeTrackSegments(comp.node1) or { }) == 1
					local snapped = nil
					if open0 and math.abs(nearestLength - SNAP) < SNAP_REACH then
						snapped = SNAP / length
					elseif open1 and math.abs(length - nearestLength - SNAP) < SNAP_REACH then
						snapped = 1 - SNAP / length
					end
					-- Only where that is the place meant: on a piece that curves, or whose curve the game has
					-- fitted with long tangents, that share of the curve lies up to some meters from 5 m of
					-- track, and differently on every piece: the signals at the ends of a wye of four tracks
					-- stood out of line with each other. There the signal stands
					-- where the layout has it, in line with its neighbors.
					if snapped ~= nil then
						local sx, sy = hermite(p0, t0, p1, t1, snapped)
						if math.sqrt((sx - position[1]) ^ 2 + (sy - position[2]) ^ 2) < SNAP_TRUE then
							bestAt = snapped
						end
					end
				end
				bestAlong = nx * heading[1] + ny * heading[2] >= 0
			end
		end
	end
	if bestEntity == nil then
		return nil
	end
	return bestEntity, bestAt, bestAlong, bestLength
end

-- Builds the signals { position, heading, oneWay, rightOfTrain, model } (in the world). `done(placed, missing,
-- success, details, built)` is called when the game has answered: how many were sent, how many found no track,
-- whether the game built them all, a line about each signal it refused, for the log, and how many it built.
function signals.place(list, done)
	local byEdge, order = { }, { }
	local missing = 0
	local details, detailsOf = { }, { }
	for i = 1, #list do
		local signal = list[i]
		local entity, at, along, length = signals.locate(signal.position, signal.heading)
		if entity == nil then
			missing = missing + 1
		else
			local comp = api.engine.getComponent(entity, api.type.ComponentType.BASE_EDGE)
			details[#details + 1] = string.format(
				"signal at (%.1f, %.1f) on piece %d of %.1f m, %.1f m from its start (%d tracks meet there), %.1f m from its end (%d), %s, %s",
				signal.position[1], signal.position[2], entity, length, at * length,
				#(api.engine.system.streetSystem.getNodeTrackSegments(comp.node0) or { }), (1 - at) * length,
				#(api.engine.system.streetSystem.getNodeTrackSegments(comp.node1) or { }),
				signal.oneWay and "one-way" or "two-way", along and "along the piece" or "against the piece")
			if byEdge[entity] == nil then
				byEdge[entity] = { }
				detailsOf[entity] = { }
				order[#order + 1] = entity
			end
			table.insert(detailsOf[entity], details[#details])
			-- (not left: for trains that run the way the piece of track does, with the signal on their right)
			local left = not along
			if not signal.rightOfTrain then
				left = not left
			end
			table.insert(byEdge[entity], { at = at, left = left, oneWay = signal.oneWay, model = signal.model })
		end
	end
	if #order == 0 then
		done(0, missing, false)
		return
	end

	-- All in one build first. If the game refuses that, each piece of track by itself: one signal the game does
	-- not accept then costs only itself, and the log says which it was.
	signals.send(order, byEdge, function(sent, success)
		if success or #order == 1 then
			done(sent, missing, success, success and { } or details, success and sent or 0)
			return
		end
		local total, built, refused = sent, 0, { }
		local function nextPiece(i)
			if i > #order then
				done(total, missing, false, refused, built)
				return
			end
			local entity = order[i]
			local ok, problem = pcall(signals.send, { entity }, byEdge, function(count, pieceSuccess)
				if pieceSuccess then
					built = built + count
				else
					for k = 1, #detailsOf[entity] do
						refused[#refused + 1] = detailsOf[entity][k]
					end
				end
				nextPiece(i + 1)
			end)
			if not ok then
				refused[#refused + 1] = "piece " .. tostring(entity) .. ": " .. tostring(problem)
				nextPiece(i + 1)
			end
		end
		nextPiece(1)
	end)
end

-- Sends one build that puts the signals `byEdge[entity]` on the pieces of track `order`. `answer(sent, success)`.
function signals.send(order, byEdge, answer)
	local player = api.engine.util.getPlayer()
	local edgesToAdd, edgesToRemove, objectsToAdd = { }, { }, { }
	local placeholder = -400000000
	for i = 1, #order do
		local entity = order[i]
		local comp = api.engine.getComponent(entity, api.type.ComponentType.BASE_EDGE)
		local objects = { }
		for __, o in ipairs(comp.objects or { }) do
			objects[#objects + 1] = { o[1], o[2] }
		end
		local segment = api.type.SegmentAndEntity.new()
		segment.entity = -i
		segment.type = 1		-- track
		segment.comp = comp
		local owned = api.engine.getComponent(entity, api.type.ComponentType.PLAYER_OWNED)
		if owned then
			segment.playerOwned = owned
		end
		for __, signal in ipairs(byEdge[entity]) do
			objects[#objects + 1] = { placeholder, api.type.enum.EdgeObjectType.SIGNAL }
			placeholder = placeholder - 1
			local object = api.type.SimpleStreetProposal.EdgeObject.new()
			object.edgeEntity = segment.entity
			object.param = signal.at
			object.oneWay = signal.oneWay
			object.left = signal.left
			object.model = signal.model
			object.playerEntity = player
			-- Known limit (2026-10-08): a signal set with the game's tool keeps the tool's settings
			-- ({ oneWay = 1 or 2, seed, year }) and gets a name; one added this way has { seed = 0 } only. The
			-- signal is one-way all the same (its type is), but the tool calls it "Not Compatible" when another
			-- signal is held over it. Setting `object.params` here is accepted and ignored, and the API has no
			-- other way to give an edge object its settings. The mod Auto Signals has the same limit.
			objectsToAdd[#objectsToAdd + 1] = object
		end
		segment.comp.objects = objects
		edgesToAdd[#edgesToAdd + 1] = segment
		edgesToRemove[#edgesToRemove + 1] = entity
	end

	local proposal = api.type.SimpleProposal.new()
	proposal.streetProposal.edgesToRemove = edgesToRemove
	proposal.streetProposal.edgesToAdd = edgesToAdd
	proposal.streetProposal.edgeObjectsToAdd = objectsToAdd
	local context = api.type.Context.new()
	context.player = player
	local sent = #objectsToAdd
	api.cmd.sendCommand(api.cmd.makeWorldBuildProposalCmd(proposal, context, false, true), function(_data, success)
		answer(sent, success)
	end)
end

return signals
