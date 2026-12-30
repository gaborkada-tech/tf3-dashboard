-- The throat of a station: the tracks beyond an end of the station that lead its tracks to a double-track line.
-- Built so far: the Parallel design. Every pair of platform tracks has its own way in, its own way out, and its own
-- crossover right before the platforms (the Paired design of the Station Throat layout, made general here: pairs
-- and single tracks anywhere across the station, and passthrough tracks).
--
-- Passthrough tracks: the line runs into them. Two passthrough tracks are the line tracks running on straight
-- through the station; the platform tracks leave them in the throat. One passthrough track takes both line tracks:
-- one moves over onto it, the other joins it with a switch, after the platform tracks have left.
--
-- A throat is worked out in a frame of its own: the line comes from -x, the station's track ends are at x = 0, the
-- two line tracks are 5 m apart, the arriving one on the right of a train heading for the station (y = -2.5).
-- throat.ofStation puts it at the ends of a station (layout.lua). Its tracks start LINK short of the station's
-- track ends: tracks of two constructions cannot share a node in one build, so the game script lays the short
-- pieces between once both are there (links.lua).

local lib = require "advanced_station_builder::/stations/advanced_station_builder/track_lib.lua"
local layout = require "advanced_station_builder::/stations/advanced_station_builder/layout.lua"
local param_util = require "::/scripts/construction/param_util.tl"

local sin, cos, tan, acos, asin, max, min, abs = math.sin, math.cos, math.tan, math.acos, math.asin, math.max, math.min, math.abs

local throat = { }

-- the gap between a station track's end and the throat track that continues it (links.lua lays the piece between)
throat.LINK = 0.5

-- plain track at the open ends of the line
local STUB = 10
-- where a station track's exit signal stands: this far before the end of its throat track, on the plain track
-- between the pair's crossover and the station (END_STUB); and a passthrough track's, this far outside the station
-- (where the game's own signal tool sets one nearest the station on a straight track: 1 m from the joint to the
-- link piece)
local EXIT_SIGNAL = 1.0
-- distance between two tracks of a pair, and between the two tracks of the line
local D = 5
-- a track that left a diagonal has to be this far beside it where the next one leaves (half a track spacing works
-- in the game), and this far where a switch to the other side follows
local BRANCH_CLEAR = 2.5
local OPPOSITE_CLEAR = 3
-- how far a switch or crossing has to be beside a track that does not meet it there
local TRACK_APART = 2.4
-- the steepest a diagonal runs against the line
local STEEPEST = math.rad(30)
-- how much tighter than the radius set the tightest piece of a throat may come out (as a part of it)
local RADIUS_MARGIN = 0.02
-- how far a platform track's straight may be off its line where it is one piece of track with its curve
local STRAIGHT_OFF = 0.35
-- the shortest and the longest tangent a re-fitted piece of track may have, as a part of the piece's length (the
-- game could not make a shape for a piece with tangents of 0.7 and 3 times its length; 2.6 is the most seen built)
local TANGENT_LEAST = 0.6
local TANGENT_MOST = 2.6
-- how much wider than the radius needs the curves may be drawn to get a straight onto its line (as a part)
local WIDER_FOR_STRAIGHT = 0.25
-- how much longer a throat may get for a straight run to have room for a node of its own
local LONGER_FOR_STRAIGHT = 15
-- a node of a straight run lies no closer than this beside another track
local SEPARATE_CLEAR = 3
-- A node of two edges stays where it is put if no switch or crossing is nearer than this along the track, on either
-- side (the game joined every piece under 40.1 m and kept every one from 43.6 m). The game was seen to close with a
-- failed assertion while it drew a ghost that had such a node closer to a switch, so none is handed over.
local KEPT = 45
-- the least distance between two switches, or a switch and a crossing, on one track (0 m is refused by the game)
local SWITCH_GAP = 5
-- plain track between a pair's crossover and the station's track ends: room for a signal, which snaps to 5 m from
-- the end of a track
local END_STUB = 5

-- (55 m is the tightest the game's own track tool builds)
throat.radii = { 55, 60, 70, 80, 100, 120, 150, 190, 250, 300 }

-- The base game's track types (Track Type setting: simple, standard, high-speed): top speed in m/s and the
-- coefficients of the speed of a curve, a * (radius + b) ^ c (speed and speedCoeffs of their street templates).
local TRACK_SPEEDS = {
	{ 27.777, 0.85, 30, 0.6 },
	{ 44.44, 0.85, 30, 0.6 },
	{ 97.2, 0.9, 15, 0.63 },
}

-- The radius at which a curve of the track type is as fast as the track itself.
function throat.topSpeedRadius(trackType)
	local t = TRACK_SPEEDS[trackType] or TRACK_SPEEDS[2]
	return (t[1] / t[2]) ^ (1 / t[4]) - t[3]
end

throat.lastStraights = { }
-- where a passthrough track's way in meets its switch (x on the line's middle), as the last throat made them
throat.lastPassNodes = { }

-- The angle a diagonal can have against the track it leaves, for tracks at the given distances from that track:
-- as steep as the curves of the radius r allow for the first track (the two curves of its turnout fill the
-- distance), no steeper than the next track's switch needs to be clear of the track before, and no steeper than
-- STEEPEST.
local function fanAngle(distances, r, r2, steepest)
	local b = min(steepest or STEEPEST, acos(max(-1, 1 - distances[1] / (r + (r2 or r)))))
	local clear = lib.clearLength(min(r, r2 or r), BRANCH_CLEAR)
	for k = 2, #distances do
		b = min(b, asin(min(1, (distances[k] - distances[k - 1]) / clear)))
	end
	return b
end

-- A diagonal at the angle b that leaves a straight track at (x0, y0) to the side sgn (1 left, -1 right) and lets
-- off a track at every one of the given distances from that track (in rising order): each turns back to run
-- beside it. With `lead`, a path that ends at that place, the diagonal is that track going on, not a branch of
-- it. Returns the tracks, each one path from where it leaves the diagonal (the last one is the diagonal itself).
-- A track is one path with its curve, because the place where the two meet lies close beside the diagonal, where
-- the game keeps no node.
local function fan(lead, x0, y0, sgn, distances, r, r2, b)
	-- (r: the radius of the curve away from the track, r2: of the curves back. They differ where two diagonals
	-- run side by side.)
	local rise = r2 * (1 - cos(b))      -- what a curve back moves a track sideways
	local diagonal = (lead or lib.newPath(x0, y0, 0)):arc(r, sgn * b)
	local reached = r * (1 - cos(b))
	local tracks = { }
	for k = 1, #distances do
		diagonal:straight((distances[k] - rise - reached) / sin(b))
		reached = distances[k] - rise
		if k < #distances then
			diagonal:mark(diagonal.len)
			local x, y, h = diagonal:endPose()
			tracks[k] = lib.newPath(x, y, h):arc(r2, -sgn * b)
		else
			tracks[k] = diagonal:arc(r2, -sgn * b)
		end
	end
	return tracks
end

-- How far the place (px, py) is from the nearest of the paths, the path `own` left out.
local function besideOthers(paths, own, px, py)
	local best = math.huge
	for i = 1, #paths do
		local path = paths[i]
		if path ~= own then
			for s = 0, path.len, 1 do
				local x, y = path:pose(s)
				best = min(best, math.sqrt((x - px) ^ 2 + (y - py) ^ 2))
			end
		end
	end
	return best
end

-- A node on a track at the place x, on its last stretch (which is straight and runs along x).
local function markAt(path, x)
	local p = path.prims[#path.prims]
	path:mark(p.s0 + (x - p.x))
end

-- A crossover both ways between two tracks that run along x at ya and yb, from x on: two connections that cross.
local function scissors(paths, upper, lower, ya, yb, x, r)
	local length = lib.shiftLength(r, yb - ya)
	local one = lib.newPath(x, ya, 0):shift(r, yb - ya)
	local other = lib.newPath(x, yb, 0):shift(r, ya - yb)
	lib.markCrossings({ one, other })
	paths[#paths + 1] = one
	paths[#paths + 1] = other
	for _, track in ipairs({ upper, lower }) do
		markAt(track, x)
		markAt(track, x + length)
	end
end

-- The tracks of a throat whose line starts at x0, for the station seen from the throat (`spec`, see
-- throat.ofStation). Returns the paths and how long the throat is.
-- r: the radius the curves are drawn at; asked: the radius set (a crossover's two legs are each two pieces of one
-- curve, which come out as drawn, so they take the radius set); gap: the least distance between two switches, or a
-- switch and a crossing, on one track; extra: more length, for a straight run that lacks a little room for a node;
-- rp: the radius a passthrough track's way in from the line tracks is drawn at (spec.passRadius if not given).
local function tracksOf(spec, r, gap, x0, asked, extra, steepest, rp)
	local rc = asked or r
	local crossover = lib.shiftLength(rc, D)
	local endStub = END_STUB
	local paths = { }
	throat.lastPassNodes = { }
	-- where the line starts: the throat's length counts from there
	local origin = x0
	local out, into                              -- the departing track of the line, and the arriving one
	-- where a place x on the two line tracks lies along them: x - s0
	local s0 = x0
	-- with one line track, the path that starts at its open end (signals)
	local lineStart
	-- One line track that goes on as one passthrough track: it runs straight through, and the station's tracks
	-- leave it to both sides (`out` is that track; `into` is not used).
	local straightThrough = spec.lineTracks == 1 and spec.singleIsPassthrough
	-- One line track and a station of one track, with no other track: the line track runs straight on as the
	-- station's track (`out`; there is no `into`). A wye would split it into two halves that only meet again.
	local alone = spec.lineTracks == 1 and spec.mode == "merge" and #spec.groups == 0
		and not (spec.besides and (spec.besides[1] or spec.besides[-1]))
	if straightThrough then
		out = lib.newPath(x0, 0, 0)
		into = lib.newPath(x0, 0, 0)
	elseif alone then
		lineStart = lib.newPath(x0, 0, 0):straight(STUB)
		paths[#paths + 1] = lineStart
		out = lib.newPath(x0 + STUB, 0, 0)
		x0 = out.x
		s0 = x0
	elseif spec.lineTracks == 1 then
		-- One line track: it splits in a wye into two tracks 5 m apart, which go on as the two line tracks of a
		-- Directional throat from x0 on. A train takes either half, so no crossover is needed. Where passthrough
		-- tracks go on from them, the wye is drawn for the track's top speed (spec.passRadius).
		local wyeAt = x0 + STUB
		local rw = spec.passRadius and (rp or spec.passRadius) or r
		lineStart = lib.newPath(x0, 0, 0):straight(STUB)
		paths[#paths + 1] = lineStart
		out = lib.newPath(wyeAt, 0, 0):shift(rw, D / 2)
		into = lib.newPath(wyeAt, 0, 0):shift(rw, -D / 2)
		x0 = out.x
		s0 = x0 - out.len
		if spec.passRadius then
			throat.lastPassNodes[#throat.lastPassNodes + 1] = wyeAt
		end
	else
		out = lib.newPath(x0, D / 2, 0)
		into = lib.newPath(x0, -D / 2, 0)
	end
	local mode = spec.mode
	-- whether the line tracks run on straight past the fans: into a pair of platform tracks ("pair"), on as
	-- passthrough tracks ("through"), or to where they meet a single track ("merge"); with the line at a platform
	-- ("platform") each ends as a diagonal
	local straightLine = mode ~= "platform"

	-- the platform tracks beside the line, by side and from the line outwards: { nearer track, further track } of a
	-- pair, { track, single = true } of a single track, as distances from the middle of the line
	local sides = { [1] = { }, [-1] = { } }
	for _, g in ipairs(spec.groups) do
		local sgn = g[1] > 0 and 1 or -1
		local list = sides[sgn]
		if g[2] then
			list[#list + 1] = { min(abs(g[1]), abs(g[2])), max(abs(g[1]), abs(g[2])) }
		else
			list[#list + 1] = { abs(g[1]), single = true }
		end
	end
	for _, sgn in ipairs({ 1, -1 }) do
		table.sort(sides[sgn], function(m, n) return m[1] < n[1] end)
	end

	-- every platform track: { path, y, single = whether it has no partner (no crossover) }
	local platform = { }
	local function take(tracks, sgn, ys, singles)
		for k = 1, #tracks do
			platform[#platform + 1] = { tracks[k], sgn * ys[k], single = singles and singles[k] or false }
			paths[#paths + 1] = tracks[k]
		end
	end

	local fans = { }
	local placed = { }
	-- the Fan and Directional designs: where the crossover between the line tracks starts, and with the line at a
	-- platform, where each line track moves over onto the nearest track of its side
	local lineScissors, leadShift
	if spec.design == "fan" or spec.design == "directional" then
		-- Each line track fans out to every track on its own side, a switch for each. No track crosses another, and
		-- no pair needs a crossover of its own. Fan: one crossover between the two line tracks right behind their
		-- open ends first, so that a train on either reaches every track of the station. Directional: none, each
		-- line track only reaches its own side (the arriving track the platforms for one direction, the departing
		-- track those for the other); where the station's tracks all lie on one side of the line, one direction
		-- would have none, so the crossover is there after all.
		local count = { [1] = #sides[1], [-1] = #sides[-1] }
		for _, sgn in ipairs({ 1, -1 }) do
			if spec.split or (spec.besides and spec.besides[sgn]) or mode == "pair" then
				count[sgn] = count[sgn] + 1
			end
		end
		local lopsided = (count[1] == 0) ~= (count[-1] == 0)
		local x = x0 + STUB
		if (spec.design == "fan" or lopsided) and spec.lineTracks ~= 1 then
			lineScissors = x0 + STUB
			x = lineScissors + crossover + gap
			placed[#placed + 1] = { out, lineScissors + crossover }
			placed[#placed + 1] = { into, lineScissors + crossover }
		end
		for _, sgn in ipairs({ 1, -1 }) do
			local ys, distances, singles = { }, { }, { }
			-- (from the line track's middle: 0 where one line track runs straight through, else 2.5 m)
			local from = straightThrough and 0 or D / 2
			if straightThrough and spec.besides and spec.besides[sgn] then
				ys[1], distances[1], singles[1] = D, D, true
			end
			for k, g in ipairs(sides[sgn]) do
				for i = 1, g.single and 1 or 2 do
					-- (with the line at a platform, the nearest track is the line track itself moved over)
					if straightLine or k > 1 or i > 1 then
						ys[#ys + 1] = g[i]
						distances[#distances + 1] = g[i] - from
						singles[#singles + 1] = true
					end
				end
			end
			if #distances > 0 then
				local lead = (sgn == 1 or straightThrough) and out or into
				local at = x
				-- (one line track that runs straight through: both fans leave it, the second one where the first
				-- one's diagonal is clear of it for a switch to the other side: its curve, then its straight, which
				-- moves away more slowly than the curve would)
				if straightThrough and fans[1] and fans[1].lead == out then
					local b = fans[1].b
					local clear = OPPOSITE_CLEAR + 0.25
					local along
					if r * (1 - cos(b)) >= clear then
						along = math.sqrt(2 * r * clear - clear * clear)
					else
						along = r * sin(b) + (clear - r * (1 - cos(b))) / tan(b)
					end
					at = x + max(gap, along)
				end
				fans[#fans + 1] = { lead = lead, x = at, y = straightThrough and 0 or nil, sgn = sgn, distances = distances,
					ys = ys, singles = singles, b = fanAngle(distances, r, r, steepest), r = r, r2 = r }
				placed[#placed + 1] = { lead, at }
			end
		end
		if not straightLine then
			leadShift = x + max(gap, lib.clearLength(r, OPPOSITE_CLEAR))
		end
	else
		-- Two diagonals to each side, one for arriving and one for departing trains, one of them crossing the other line
		-- track; the further track of a pair crosses the other diagonal on its way, unless it is the last pair's. Mostly
		-- the two sides mirror each other (crossedForm below). Otherwise, as one double track to each side, the sides
		-- one after the other: on the side of the departing line track (sgn = 1) the diagonal from that track is the
		-- outer one and takes the further track of every pair; the one from the arriving track crosses the departing
		-- track and takes the nearer ones; on the other side it is the other way round. A single track is taken by the
		-- outer diagonal.
		local made = { }
		for _, sgn in ipairs({ spec.firstSide, -spec.firstSide }) do
			local list = sides[sgn]
			if #list > 0 then
				local near, far = sgn == 1 and out or into, sgn == 1 and into or out
				local outer, inner, outerYs, innerYs, outerSingles = { }, { }, { }, { }, { }
				for k = 1, #list do
					local g = list[k]
					if not g.single then
						inner[#inner + 1], innerYs[#innerYs + 1] = g[1] + D / 2, g[1]
					end
					local y = g.single and g[1] or g[2]
					outer[#outer + 1], outerYs[#outerYs + 1] = y - D / 2, y
					outerSingles[#outer] = g.single or false
				end
				-- The two diagonals of a side are one double track that turns away from the line, as one builds it by
				-- hand, with the two switches in line on the two line tracks. Both leave at the same place, in curves
				-- around one center: the near track's on the inside with the radius r, the far track's outside of it
				-- with r + 5 m. They run on 5 m apart, and turn back the other way round, the near track's now outside,
				-- so that both curves of a track add up the same and the two end side by side.
				local b = fanAngle(outer, r, r + D, steepest)
				if #inner > 0 then
					b = min(b, fanAngle(inner, r + D, r, steepest))
				end
				-- With the line at a platform, the far tracks' diagonals of the two sides cross in the middle of the
				-- line, and the first track leaves each right behind that crossing: its switch has to be clear of the
				-- other side's diagonal, and no closer to the crossing than two switches may be.
				if not straightLine and #inner > 0 and #list >= 2 then
					local function beside(angle)
						return inner[1] - r * (1 - cos(angle)) - D / 2
					end
					while b > math.rad(5) and (2 * beside(b) * cos(b) < OPPOSITE_CLEAR + 0.25 or beside(b) / sin(b) < gap + 0.25) do
						b = b - math.rad(0.1)
					end
				end
				-- Where the line tracks run on, the far track's diagonal crosses the near line track, and its first track
				-- leaves it behind that crossing: that switch has to be as clear of the line track as of the other
				-- side's diagonal above. (The wider the curves are drawn, the later the track turns back, and the closer
				-- to the line track it leaves.)
				if straightLine and #inner > 0 then
					local function beyond(angle)
						return inner[1] - r * (1 - cos(angle)) - D
					end
					while b > math.rad(5) and (beyond(b) < OPPOSITE_CLEAR + 0.25 or beyond(b) / sin(b) < gap + 0.25) do
						b = b - math.rad(0.1)
					end
				end
				-- from the switches to where the far track's diagonal crosses the near line track
				local along
				if (r + D) * (1 - cos(b)) >= D then
					along = math.sqrt((r + D) ^ 2 - r ^ 2)
				else
					along = (r + D) * sin(b) + (D - (r + D) * (1 - cos(b))) / tan(b)
				end
				made[#made + 1] = { sgn = sgn, near = near, far = far, outer = outer, inner = inner, outerYs = outerYs,
					innerYs = innerYs, outerSingles = outerSingles, b = b, along = along }
			end
		end
		local opposite = max(gap, lib.clearLength(r, OPPOSITE_CLEAR))
		-- Where the line tracks run on and both sides have pairs: the two sides mirror each other, and the two
		-- diagonals of a side are parallel, 5 m apart. The far line track's diagonal leaves first, crosses the near
		-- line track and is the outer one: it takes the further track of every pair (and a single track). The near
		-- line track's diagonal leaves where it runs 5 m inside that one, and takes the nearer tracks. The two
		-- sides' outer diagonals leave the two line tracks at the same place and cross each other between them.
		local function crossedForm()
			if not (straightLine and #made == 2 and #made[1].inner > 0 and #made[2].inner > 0) then
				return nil
			end
			local forms = { }
			local b = steepest or STEEPEST
			for i, m in ipairs(made) do
				local f = { farD = { }, nearD = { } }
				for k, y in ipairs(m.outerYs) do
					f.farD[k] = y + D / 2
				end
				for k, y in ipairs(m.innerYs) do
					f.nearD[k] = y - D / 2
				end
				b = min(b, fanAngle(f.farD, r, r, steepest), fanAngle(f.nearD, r, r, steepest))
				forms[i] = f
			end
			-- where the outer diagonal has crossed the near line track (`along` behind its switch), and where the
			-- inner one leaves to run 5 m inside it (`behind`): the inner switch has to lie clear behind that
			-- crossing and as far beside the outer diagonal as a node beside a track has to be, at a shallower angle
			-- where it does not
			local function along(angle)
				if r * (1 - cos(angle)) >= D then
					return math.sqrt(r * r - (r - D) ^ 2)
				end
				return r * sin(angle) + (D - r * (1 - cos(angle))) / tan(angle)
			end
			local function behind(angle)
				return D * (1 + cos(angle)) / sin(angle)
			end
			-- (how far the outer diagonal has moved away from its line track `ahead` behind its switch)
			local function moved(angle, ahead)
				if ahead <= r * sin(angle) then
					return r - math.sqrt(r * r - ahead * ahead)
				end
				return r * (1 - cos(angle)) + (ahead - r * sin(angle)) * tan(angle)
			end
			local function clear(angle)
				return behind(angle) - along(angle) >= gap + 0.25 and moved(angle, behind(angle)) - D >= TRACK_APART + 0.25
			end
			while b > math.rad(5) and not clear(b) do
				b = b - math.rad(0.1)
			end
			if not clear(b) then
				return nil
			end
			for _, f in ipairs(forms) do
				f.b, f.along, f.behind = b, along(b), behind(b)
			end
			return forms
		end
		local forms = crossedForm()
		if forms then
			local x = x0 + STUB
			for i, m in ipairs(made) do
				local f = forms[i]
				placed[#placed + 1] = { m.far, x, "switch" }
				placed[#placed + 1] = { m.near, x + f.along, "crossing" }
				placed[#placed + 1] = { m.near, x + f.behind, "switch" }
				fans[#fans + 1] = { lead = m.far, x = x, sgn = m.sgn, distances = f.farD, ys = m.outerYs,
					singles = m.outerSingles, b = f.b, r = r, r2 = r }
				fans[#fans + 1] = { lead = m.near, x = x + f.behind, sgn = m.sgn, distances = f.nearD, ys = m.innerYs,
					b = f.b, r = r, r2 = r }
			end
		else
			-- otherwise the two diagonals of a side leave at one place, as one double track (concentric curves),
			-- each side as early as its nodes keep clear of those of the side before
			local function nodes(m, x)
				if #m.inner == 0 then
					return { { m.near, x, "switch" } }
				end
				return { { m.near, x, "switch" }, { m.far, x, "switch" }, { m.near, x + m.along, "crossing" } }
			end
			local function fits(list)
				for i = 1, #placed do
					local q = placed[i]
					for _, node in ipairs(list) do
						if q[1] == node[1] and abs(q[2] - node[2]) < opposite - 0.001 then
							return false
						end
					end
				end
				return true
			end
			for _, m in ipairs(made) do
				local x = x0 + STUB
				while straightLine and not fits(nodes(m, x)) do
					x = x + 0.5
				end
				for _, node in ipairs(nodes(m, x)) do
					placed[#placed + 1] = node
				end
				fans[#fans + 1] = { lead = m.near, x = x, sgn = m.sgn, distances = m.outer, ys = m.outerYs, singles = m.outerSingles, b = m.b, r = r, r2 = r + D }
				if #m.inner > 0 then
					fans[#fans + 1] = { lead = m.far, x = x, sgn = m.sgn, distances = m.inner, ys = m.innerYs, b = m.b, r = r + D, r2 = r }
				end
			end
		end
	end

	-- A line track that does not run on straight ends as the diagonal of its last fan; the fans before that are
	-- switches on it.
	local last = { }
	if not straightLine and spec.design == "parallel" then
		for i = 1, #fans do
			local f = fans[i]
			if last[f.lead] == nil or f.x > last[f.lead].x then
				last[f.lead] = f
			end
		end
	end
	local switches = { }      -- nodes on the two line tracks: { track, x }
	for i = 1, #fans do
		local f = fans[i]
		local y = f.y or (f.lead == out and D / 2 or -D / 2)
		if last[f.lead] == f then
			f.lead:straight(f.x - x0)
			take(fan(f.lead, f.x, y, f.sgn, f.distances, f.r, f.r2, f.b), f.sgn, f.ys, f.singles)
		else
			switches[#switches + 1] = { f.lead, f.x }
			take(fan(nil, f.x, y, f.sgn, f.distances, f.r, f.r2, f.b), f.sgn, f.ys, f.singles)
		end
	end
	if lineScissors then
		local one = lib.newPath(lineScissors, D / 2, 0):shift(rc, -D)
		local other = lib.newPath(lineScissors, -D / 2, 0):shift(rc, D)
		lib.markCrossings({ one, other })
		paths[#paths + 1] = one
		paths[#paths + 1] = other
		for _, track in ipairs({ out, into }) do
			track:mark(lineScissors - s0)
			track:mark(lineScissors + crossover - s0)
		end
	end
	if leadShift then
		for _, sgn in ipairs({ 1, -1 }) do
			local lead = sgn == 1 and out or into
			local y = sides[sgn][1][1]
			lead:straight(leadShift - x0):shift(r, sgn * (y - D / 2))
			take({ lead }, sgn, { y }, { true })
		end
	end

	-- Every pair's own crossover lies at the wide end, right before the platforms, all at one place: a train that
	-- changes tracks there is clear of it soonest, so one waiting for it on the line waits shortest. Where the throat
	-- ends: behind the pair that needs the most room, a crossover starting where the pair's two tracks have
	-- finished their curves and nothing else runs between or beside them.
	if mode == "pair" then
		platform[#platform + 1] = { out, D / 2, line = true, single = spec.design ~= "parallel" }
		platform[#platform + 1] = { into, -D / 2, line = true, single = spec.design ~= "parallel" }
		paths[#paths + 1] = out
		paths[#paths + 1] = into
	end
	table.sort(platform, function(m, n) return m[2] < n[2] end)
	-- the pairs and single tracks, from right to left
	local units = { }
	do
		local i = 1
		while i <= #platform do
			if platform[i].single or platform[i + 1] == nil or platform[i + 1].single then
				units[#units + 1] = { platform[i] }
				i = i + 1
			else
				units[#units + 1] = { platform[i], platform[i + 1] }
				i = i + 2
			end
		end
	end
	local finish = x0 + STUB
	-- (the crossover between the line tracks, and plain track behind it before the station, as before a pair's)
	if lineScissors then
		finish = max(finish, lineScissors + crossover + endStub)
	end
	for _, unit in ipairs(units) do
		-- (behind the end of a curve it starts after 5 m, whatever the gap between switches is: the end of a curve
		-- is no node, and the straight behind it is one piece with the curve, which the longer it is the more it
		-- is off its line)
		local x = x0 + STUB - gap
		for _, track in ipairs(unit) do
			if not track.line then
				local curveEnd = track[1]:endPose()
				x = max(x, curveEnd + D - gap)
				throat.lastStraights[#throat.lastStraights + 1] = { track[2], curveEnd, path = track[1], base = track[1].len }
				finish = max(finish, curveEnd + endStub)
			end
		end
		if #unit == 2 then
			local lower, upper = unit[1], unit[2]
			for k = 1, #paths do
				local path = paths[k]
				-- (a line track that runs into its own pair has no length yet)
				if path ~= lower[1] and path ~= upper[1] and #path.prims > 0 then
					for s = 0, path.len, 1 do
						local px, py = path:pose(s)
						if py > lower[2] - SEPARATE_CLEAR and py < upper[2] + SEPARATE_CLEAR then
							x = max(x, px)
						end
					end
				end
			end
			finish = max(finish, x + gap + crossover + endStub)
		end
	end

	-- What the line tracks do at their end, where they do not run into a pair: on as passthrough tracks, or onto a
	-- single track. It starts behind the last node on them, and behind every track that runs close to the middle.
	-- passthrough: the tracks that go on through the station (they end at the station's tracks' ends, not LINK
	-- short of them); stationTracks: tracks of their own that end before a station track.
	local passthrough, stationTracks = { }, { }
	local lineEnds = { }      -- where the end of the line is, for `finish`
	if straightThrough then
		-- the line track goes on as the passthrough track (it runs on into the station's in one piece: see
		-- throat.joinPassthrough)
		local lastNode = x0 + STUB
		for i = 1, #placed do
			lastNode = max(lastNode, placed[i][2])
		end
		passthrough = { out }
		lineEnds[#lineEnds + 1] = lastNode + gap
		paths[#paths + 1] = out
	elseif mode == "through" or mode == "merge" then
		local lastNode = x0 + STUB
		for i = 1, #placed do
			lastNode = max(lastNode, placed[i][2])
		end
		local beside = spec.besides and (spec.besides[1] or spec.besides[-1])
		local half = (spec.split or (beside and D) or D / 2) + SEPARATE_CLEAR
		-- Where the other tracks have left the middle of the throat (within `limit` of the line's middle), on one
		-- side of it (sgn) or on both.
		local function clearAfter(limit, sgn)
			local clear = x0 + STUB
			for k = 1, #paths do
				local path = paths[k]
				if path ~= out and path ~= into and #path.prims > 0 then
					for s = 0, path.len, 1 do
						local px, py = path:pose(s)
						local across = sgn and sgn * py or abs(py)
						if across < limit and (sgn == nil or across > D / 2 + 0.1) then
							clear = max(clear, px)
						end
					end
				end
			end
			return clear
		end
		local base = lastNode + max(gap, lib.clearLength(r, OPPOSITE_CLEAR))
		-- Where station tracks lie right beside the passthrough tracks (or the single one), the line tracks feed
		-- them directly, each only its own: a crossover between the line tracks ahead of that lets a train on
		-- either line track reach either of them, so that they stand in for each other like the two tracks of a
		-- pair. It lies right behind the fans, as soon as nothing else runs beside the line tracks; what comes
		-- after it on each side only needs that side to be clear (the tracks of the other side cross the middle
		-- earlier on).
		-- (the Fan design has its crossover between the line tracks at the start already; in the Directional design
		-- the tracks beside the passthrough tracks are each for one direction)
		local needsCrossover = spec.design == "parallel"
			and ((mode == "through" and spec.split ~= nil) or (mode == "merge" and beside))
		local lineCrossover
		local after = base
		if needsCrossover then
			lineCrossover = max(base, clearAfter(D / 2 + SEPARATE_CLEAR) + gap)
			after = lineCrossover + lib.shiftLength(rc, D) + gap
		end
		local xsOf = { }
		for _, sgn in ipairs({ 1, -1 }) do
			xsOf[sgn] = max(after, clearAfter(half, sgn) + gap)
		end
		local xs = max(xsOf[1], xsOf[-1])
		if lineCrossover then
			local length = lib.shiftLength(rc, D)
			local one = lib.newPath(lineCrossover, D / 2, 0):shift(rc, -D)
			local other = lib.newPath(lineCrossover, -D / 2, 0):shift(rc, D)
			lib.markCrossings({ one, other })
			paths[#paths + 1] = one
			paths[#paths + 1] = other
			-- (the line tracks run straight from x0 at least that far)
			for _, track in ipairs({ out, into }) do
				track:mark(lineCrossover - s0)
				track:mark(lineCrossover + length - s0)
			end
			lastNode = max(lastNode, lineCrossover + length)
		end
		if mode == "through" then
			-- the line tracks go on as the passthrough tracks; a station track right beside each (the passthrough
			-- tracks lie between the two tracks of a pair) leaves it with a switch
			passthrough = { out, into }
			-- (the passthrough tracks go on from their last switch into the station's in one piece: see
			-- throat.joinPassthrough)
			lineEnds[#lineEnds + 1] = lastNode + gap
			if spec.split then
				for _, sgn in ipairs({ 1, -1 }) do
					local lead = sgn == 1 and out or into
					local at = xsOf[sgn]
					local track = lib.newPath(at, sgn * D / 2, 0):shift(r, sgn * (spec.split - D / 2))
					switches[#switches + 1] = { lead, at }
					stationTracks[#stationTracks + 1] = track
					throat.lastStraights[#throat.lastStraights + 1] = { sgn * spec.split, track.x, path = track, base = track.len }
					paths[#paths + 1] = track
					lineEnds[#lineEnds + 1] = track.x + endStub
				end
			end
		else
			local besides = spec.besides or { }
			local d = D / 2
			local function lead(sgn)
				return sgn == 1 and out or into
			end
			if spec.singleIsPassthrough then
				-- One passthrough track for both line tracks. Each line track splits where the other tracks have left
				-- the middle: out to the station track 5 m beside the passthrough track, where there is one, and in
				-- towards the middle, where the two meet in a switch and go on as the passthrough track. The way in is
				-- the only curve a train that runs through takes, so it is drawn for the track's top speed
				-- (spec.passRadius). The way out is drawn the same (a wye of two like halves): at the radius set, its
				-- curve and the long straight behind it were one piece of track whose re-fit tangents (0.7 and 3 times
				-- its length) the game could not make a shape for ("CreateShapes failed", seen in the game).
				rp = rp or spec.passRadius or r
				for _, sgn in ipairs({ 1, -1 }) do
					local track = lead(sgn)
					track:straight(xs - x0)
					if besides[sgn] then
						local station = lib.newPath(xs, sgn * d, 0):shift(rp, sgn * d)
						switches[#switches + 1] = { track, xs }
						stationTracks[#stationTracks + 1] = station
						paths[#paths + 1] = station
						lineEnds[#lineEnds + 1] = station.x + endStub
					end
					track:shift(rp, -sgn * d)
				end
				-- (the passthrough track goes on from its switch into the station's in one piece: see
				-- throat.joinPassthrough)
				out:mark(out.len)
				throat.lastPassNodes[#throat.lastPassNodes + 1] = out.x
				passthrough = { out }
				lineEnds[#lineEnds + 1] = out.x + gap
			elseif alone then
				out:straight(gap)
				stationTracks[#stationTracks + 1] = out
				lineEnds[#lineEnds + 1] = out.x + endStub
			else
				-- One track for both line tracks (a single station track the line meets). Where a station track lies 5 m
				-- beside it, the line track on that side moves over to that one, and a track from it leads in to the
				-- single track; otherwise the line track moves over onto the single track itself. The first to get there
				-- becomes the single track, the other joins it with a switch.
				local first = not besides[1] and 1 or (not besides[-1] and -1 or 1)
				local second = -first
				local single
				local track = lead(first)
				if besides[first] then
					track:straight(xs - x0):shift(r, first * d)
					stationTracks[#stationTracks + 1] = track
					throat.lastStraights[#throat.lastStraights + 1] = { track.y, track.x, path = track, base = track.len }
					local legAt = track.x + gap
					track:mark(track.len + gap)
					single = lib.newPath(legAt, first * D, 0):shift(r, -first * D)
					paths[#paths + 1] = single
				else
					track:straight(xs - x0):shift(r, -first * D / 2)
					single = track
				end
				local reached = single.x
				track = lead(second)
				local joinAt
				if besides[second] then
					track:straight(xs - x0):shift(r, second * d)
					stationTracks[#stationTracks + 1] = track
					throat.lastStraights[#throat.lastStraights + 1] = { track.y, track.x, path = track, base = track.len }
					local legAt = max(track.x + gap, reached + gap - lib.shiftLength(r, D))
					track:mark(track.len + legAt - track.x)
					local leg = lib.newPath(legAt, second * D, 0):shift(r, -second * D)
					paths[#paths + 1] = leg
					joinAt = leg.x
				else
					local from = max(xs + gap, reached + gap - lib.shiftLength(r, D / 2))
					track:straight(from - x0):shift(r, -second * D / 2)
					joinAt = track.x
				end
				single:mark(single.len + joinAt - single.x)
				-- (The single track's piece into the switch is left as the layout code makes it, not fitted again for a
				-- straighter run: fitted again, its tangents came out at 3 and 0.8 times its length, and the game could not
				-- make its shape: "CreateShapes failed", Construction Not Possible.)
				stationTracks[#stationTracks + 1] = single
				lineEnds[#lineEnds + 1] = joinAt + endStub
			end
		end
		paths[#paths + 1] = out
		paths[#paths + 1] = into
	end
	for i = 1, #lineEnds do
		finish = max(finish, lineEnds[i])
	end

	-- The straight run of a track to its pair's crossover. As one track with its curve, the layout code writes the
	-- two as one piece wherever a switch or crossing is near, and one piece can only be one curve: the straight
	-- comes out bent towards its neighbor. So the run is a track of its own where the node between the two is one
	-- the game keeps: no switch or crossing within KEPT of it, on either side, nor the open end. Where no such place
	-- exists the run stays one piece with its curve (see refit).
	finish = finish + (extra or 0)
	local crossoverAt = finish - endStub - crossover
	for _, track in ipairs(passthrough) do
		track:straight(finish - track.x + spec.link)
	end
	for _, track in ipairs(stationTracks) do
		track:straight(finish - track.x)
	end
	local runs = { }
	for i = 1, #platform do
		local track = platform[i][1]
		local x = platform[i].line and x0 or (track:endPose())
		runs[i] = lib.newPath(x, platform[i][2], 0):straight(finish - x)
		if platform[i].line then
			track:straight(finish - x0)
		end
	end
	for i = 1, #platform do
		local track = platform[i][1]
		local curveEnd = track:endPose()
		if not platform[i].line then
			local base = track.len
			-- the switches and crossings on this track, as stations on it (the run goes on from `base`)
			local junctions = { }
			if track ~= out and track ~= into then
				junctions[#junctions + 1] = 0
			end
			for k = 1, #track.marks do
				junctions[#junctions + 1] = track.marks[k]
			end
			for k = 1, #switches do
				if switches[k][1] == track then
					junctions[#junctions + 1] = switches[k][2] - s0
				end
			end
			local function crossed(other)
				local hits = lib.intersections(track, other)
				for k = 1, #hits do
					junctions[#junctions + 1] = hits[k].sa
				end
				hits = lib.intersections(runs[i], other)
				for k = 1, #hits do
					junctions[#junctions + 1] = base + hits[k].sa
				end
			end
			for k = 1, #paths do
				if paths[k] ~= track and #paths[k].prims > 0 then
					crossed(paths[k])
				end
			end
			for k = 1, #runs do
				if k ~= i then
					crossed(runs[k])
				end
			end
			-- (a pair's run ends at its crossover, a single track's at the open end)
			local limit = base + ((platform[i].single and finish or crossoverAt) - curveEnd) - KEPT
			local function kept(s, anyLength)
				if s > limit and not anyLength then
					return false
				end
				for k = 1, #junctions do
					if abs(s - junctions[k]) < KEPT then
						return false
					end
				end
				return besideOthers(paths, track, curveEnd + s - base, platform[i][2]) >= SEPARATE_CLEAR
			end
			local at = kept(base) and base or nil
			for k = 1, #junctions do
				local s = junctions[k] + KEPT
				if s > base and (at == nil or s < at) and kept(s) then
					at = s
				end
			end
			if at then
				track:straight(at - base)
				local from = curveEnd + at - base
				local run = lib.newPath(from, platform[i][2], 0):straight(finish - from)
				paths[#paths + 1] = run
				platform[i][1] = run
			else
				track:straight(finish - curveEnd)
				-- (how much longer the throat would have to be for this run to get its node)
				local s = kept(base, true) and base or nil
				for k = 1, #junctions do
					local c = junctions[k] + KEPT
					if c > base and (s == nil or c < s) and kept(c, true) then
						s = c
					end
				end
				if s then
					throat.lastShort = max(throat.lastShort or 0, s - limit)
				end
			end
		end
	end
	for i = 1, #switches do
		switches[i][1]:mark(switches[i][2] - s0)
	end
	for _, unit in ipairs(units) do
		if #unit == 2 then
			scissors(paths, unit[2][1], unit[1][1], unit[2][2], unit[1][2], crossoverAt, rc)
		end
	end
	-- where arriving and departing trains cross on the level
	lib.markCrossings(paths)

	-- Signals (spec.signals: the side trains keep to, "right" or "left"). The arriving line track gets a one-way
	-- signal from lib.build where it starts, as close to its first switch as a waiting train allows; one line track,
	-- used both ways, a signal that trains leaving pass from behind. Every station track gets an exit signal at the
	-- station's end, for trains that leave there (a Directional throat: those of the departing line track's half
	-- only), and every passthrough track one for each way its trains run, just outside the station. No other open
	-- end gets one: the station tracks' ends are joined to the station.
	if spec.signals then
		for _, path in ipairs(paths) do
			path.quietStart, path.quietEnd = true, true
		end
		-- (with right-hand running the arriving track is on the right of a train heading for the station)
		local arriving = spec.signals == "right" and into or out
		local departing = arriving == into and out or into
		if spec.lineTracks == 1 then
			local line = lineStart or out
			line.way, line.quietStart = "both", false
		else
			arriving.way, departing.way = "forward", "backward"
			arriving.quietStart, departing.quietStart = false, false
		end
		local passing = { }
		for _, track in ipairs(passthrough) do
			passing[track] = true
			local s = track.len - spec.link - EXIT_SIGNAL
			-- (two line tracks: each passthrough track has one way; one line track: both)
			-- (the two of a track used both ways a meter apart)
			if track ~= departing or spec.lineTracks == 1 or #passthrough == 1 then
				track:signal(s - 1, true, false)
			end
			if track ~= arriving or spec.lineTracks == 1 or #passthrough == 1 then
				track:signal(s, false, false)
			end
		end
		local departingSide = departing == out and 1 or -1
		for _, path in ipairs(paths) do
			local x, y = path:endPose()
			if not passing[path] and #path.prims > 0 and abs(x - finish) < 0.01
					and not (spec.design == "directional" and spec.lineTracks ~= 1 and y * departingSide < -0.01) then
				path:signal(path.len - EXIT_SIGNAL, false, false)
			end
		end
	end
	return paths, finish - origin
end

-- Whether the switches and crossings of a throat crowd each other: two on one track closer than `gap`, or one
-- closer than TRACK_APART beside a track that does not meet it. Where the station's tracks lie further from the
-- line than in the cases the angles of the diagonals were worked out for, a diagonal can cross a track that left the
-- other diagonal right where it lets off one of its own. The throat is then made again with shallower diagonals.
local function crowded(paths, gap)
	-- every path's points every meter, and its box
	local samples = { }
	for i, path in ipairs(paths) do
		local pts, x0, y0, x1, y1 = { }, math.huge, math.huge, -math.huge, -math.huge
		for s = 0, path.len + 0.999, 1 do
			local x, y = path:pose(min(s, path.len))
			pts[#pts + 1] = { x, y }
			x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x), max(y1, y)
		end
		samples[i] = { pts = pts, box = { x0, y0, x1, y1 } }
	end
	local nodes = { }
	for i, path in ipairs(paths) do
		local stations = { 0, path.len }
		for _, s in ipairs(path.marks) do
			stations[#stations + 1] = s
		end
		table.sort(stations)
		for k = 2, #stations do
			local d = stations[k] - stations[k - 1]
			-- (the same place marked twice is one node; anything else that close is two)
			if d > 0.0001 and d < gap - 0.01 then
				return true
			end
		end
		for _, s in ipairs(path.marks) do
			local x, y = path:pose(s)
			nodes[#nodes + 1] = { x, y, i }
		end
	end
	for _, node in ipairs(nodes) do
		local x, y = node[1], node[2]
		for i, sample in ipairs(samples) do
			local b = sample.box
			if i ~= node[3] and x > b[1] - TRACK_APART and x < b[3] + TRACK_APART and y > b[2] - TRACK_APART and y < b[4] + TRACK_APART then
				local nearest = math.huge
				for _, q in ipairs(sample.pts) do
					nearest = min(nearest, (q[1] - x) ^ 2 + (q[2] - y) ^ 2)
				end
				-- (on the track, within the sampling: it meets the track there)
				if nearest > 0.6 ^ 2 and nearest < TRACK_APART ^ 2 then
					return true
				end
			end
		end
	end
	return false
end

-- Where a platform track's curve and the straight behind it are one piece of track (no node the game would keep
-- fits between them), the piece is fitted again with a wider choice of tangent lengths than the layout code tries
-- (0.8 to 1.5 times the piece's length): a long tangent at the straight end and a short one at the curve's keep the
-- straight part on its line (0.9 m off becomes 0.2 m). The piece turns tighter than its curve that way, so no fit
-- is taken that turns tighter than `tightest`.
local function refit(result, straights, tightest)
	local furthest = 0
	-- (returns how far the piece is off the track at most, how far along the track's curve, where other
	-- tracks are close, and how far along the straight behind it: curved is how many of the points belong to the
	-- curve)
	-- (bound: a fit that is off by this much or more is of no use; it is given up as soon as it is)
	local function fitOf(path, a, b, x0, y0, h0, x1, y1, h1, k0, k1, points, curved, bound)
		local length = b - a
		local mx0, my0 = length * k0 * cos(h0), length * k0 * sin(h0)
		local mx1, my1 = length * k1 * cos(h1), length * k1 * sin(h1)
		local worst, early, late = 0, 0, 0
		local bound2 = bound and bound * bound or math.huge
		-- The points of the track and the samples of the fit both run along the track, so the nearest point of a
		-- sample lies a little ahead of the nearest point of the sample before: only a window of points around it
		-- is looked at (a sample moves on by about a 48th of the points, and its curve can run ahead of the
		-- track's by more where the tangents are long).
		local reach = math.ceil(#points / 16) + 6
		local from = 1
		for n = 0, 48 do
			local u = n / 48
			local c00, c10, c01, c11 = 2 * u ^ 3 - 3 * u ^ 2 + 1, u ^ 3 - 2 * u ^ 2 + u, -2 * u ^ 3 + 3 * u ^ 2, u ^ 3 - u ^ 2
			local x = c00 * x0 + c10 * mx0 + c01 * x1 + c11 * mx1
			local y = c00 * y0 + c10 * my0 + c01 * y1 + c11 * my1
			-- how tight it turns there
			local dx = (6 * u ^ 2 - 6 * u) * (x0 - x1) + (3 * u ^ 2 - 4 * u + 1) * mx0 + (3 * u ^ 2 - 2 * u) * mx1
			local dy = (6 * u ^ 2 - 6 * u) * (y0 - y1) + (3 * u ^ 2 - 4 * u + 1) * my0 + (3 * u ^ 2 - 2 * u) * my1
			local ddx = (12 * u - 6) * (x0 - x1) + (6 * u - 4) * mx0 + (6 * u - 2) * mx1
			local ddy = (12 * u - 6) * (y0 - y1) + (6 * u - 4) * my0 + (6 * u - 2) * my1
			local speed = math.sqrt(dx * dx + dy * dy)
			if abs(dx * ddy - dy * ddx) > speed ^ 3 / tightest then
				return math.huge, math.huge, math.huge
			end
			-- (the distance to the track between its points, not to the nearest point: that alone reads up to a
			-- quarter of their spacing too much)
			local off, nearest, at = math.huge, 1, from
			for p = max(1, from - reach), min(#points - 1, from + reach) do
				local ax, ay, bx, by = points[p][1], points[p][2], points[p + 1][1], points[p + 1][2]
				local sx, sy = bx - ax, by - ay
				local along = sx * sx + sy * sy
				local t = along > 0 and max(0, min(1, ((x - ax) * sx + (y - ay) * sy) / along)) or 0
				local d = (ax + t * sx - x) ^ 2 + (ay + t * sy - y) ^ 2
				if d < off then
					off, nearest, at = d, t < 0.5 and p or p + 1, p
				end
			end
			from = at
			worst = max(worst, off)
			if worst >= bound2 then
				return math.huge, math.huge, math.huge
			end
			if nearest <= curved then
				early = max(early, off)
			else
				late = max(late, off)
			end
		end
		return math.sqrt(worst), math.sqrt(early), math.sqrt(late)
	end

	for _, list in ipairs(result.edgeLists) do
		for i = 1, #list.edges - 1, 2 do
			local first, second = list.edges[i], list.edges[i + 1]
			for _, straight in ipairs(straights) do
				local y, curveEnd, path, base = straight[1], straight[2], straight.path, straight.base
				-- the piece that holds the end of this track's curve: it comes from beside the track's line and
				-- ends on it, heading along it
				if path and abs(second[1][2] - y) < 0.01 and abs(second[2][2]) < 0.01 * abs(second[2][1])
					and abs(first[1][2] - y) > 0.01 and first[1][1] < curveEnd - 0.01 and second[1][1] > curveEnd + 1 then
					local b = base + second[1][1] - curveEnd
					-- where on the track the piece starts
					-- (every meter first, then every 5 cm around the nearest)
					local a, nearest = 0, math.huge
					local function look(from, to, step)
						for s = from, to, step do
							local px, py = path:pose(s)
							local d = (px - first[1][1]) ^ 2 + (py - first[1][2]) ^ 2
							if d < nearest then
								a, nearest = s, d
							end
						end
					end
					look(0, base, 1)
					look(max(0, a - 1), min(base, a + 1), 0.05)
					if nearest < 0.01 and b <= path.len + 0.01 and b - a > 1 then
						local points = { }
						for s = a, b, 0.5 do
							local px, py = path:pose(min(s, path.len))
							points[#points + 1] = { px, py }
						end
						-- (and the piece's end itself, which the steps of 0.5 m can fall short of)
						local ex, ey = path:pose(min(b, path.len))
						points[#points + 1] = { ex, ey }
						local x0, y0, h0 = path:pose(a)
						local x1, y1, h1 = path:pose(min(b, path.len))
						local length = b - a
						local now0 = math.sqrt(first[2][1] ^ 2 + first[2][2] ^ 2) / length
						local now1 = math.sqrt(second[2][1] ^ 2 + second[2][2] ^ 2) / length
						local curved = math.floor((base - a) / 0.5) + 1
						local best, early = fitOf(path, a, b, x0, y0, h0, x1, y1, h1, now0, now1, points, curved)
						-- (along the curve no further off than it was, or than 0.1 m: a track that leaves a diagonal
						-- is 2.5 m beside it where the next one leaves, with nothing to spare)
						local allowed = early == math.huge and 0.1 or max(early, 0.1)
						local best0, best1 = now0, now1
						-- (roughly first, then around the best)
						local function try(k0, k1)
							if k0 >= TANGENT_LEAST and k0 <= TANGENT_MOST and k1 >= TANGENT_LEAST and k1 <= TANGENT_MOST then
								local off, along = fitOf(path, a, b, x0, y0, h0, x1, y1, h1, k0, k1, points, curved, best - 0.01)
								if off < best - 0.01 and along <= allowed + 0.001 then
									best, best0, best1 = off, k0, k1
								end
							end
						end
						for k0 = TANGENT_LEAST, TANGENT_MOST + 0.01, 0.3 do
							for k1 = TANGENT_LEAST, TANGENT_MOST + 0.01, 0.3 do
								try(k0, k1)
							end
						end
						local c0, c1 = best0, best1
						for d0 = -0.2, 0.21, 0.1 do
							for d1 = -0.2, 0.21, 0.1 do
								try(c0 + d0, c1 + d1)
							end
						end
						-- (what counts is the straight: the curved part never lies exactly on the track's curve)
						local _, _, straightOff = fitOf(path, a, b, x0, y0, h0, x1, y1, h1, best0, best1, points, curved)
						furthest = max(furthest, straightOff)
						if best0 ~= now0 or best1 ~= now1 then
							first[2] = { length * best0 * cos(h0), length * best0 * sin(h0), first[2][3] }
							second[2] = { length * best1 * cos(h1), length * best1 * sin(h1), second[2][3] }
						end
					end
				end
			end
		end
	end
	return furthest
end

-- The tightest curve among the pieces of track of a result, as a radius.
local function tightestOf(result)
	local tightest = math.huge
	for _, list in ipairs(result.edgeLists) do
		for i = 1, #list.edges - 1, 2 do
			local p0, t0, p1, t1 = list.edges[i][1], list.edges[i][2], list.edges[i + 1][1], list.edges[i + 1][2]
			for n = 0, 32 do
				local u = n / 32
				local dx = (6 * u ^ 2 - 6 * u) * (p0[1] - p1[1]) + (3 * u ^ 2 - 4 * u + 1) * t0[1] + (3 * u ^ 2 - 2 * u) * t1[1]
				local dy = (6 * u ^ 2 - 6 * u) * (p0[2] - p1[2]) + (3 * u ^ 2 - 4 * u + 1) * t0[2] + (3 * u ^ 2 - 2 * u) * t1[2]
				local ddx = (12 * u - 6) * (p0[1] - p1[1]) + (6 * u - 4) * t0[1] + (6 * u - 2) * t1[1]
				local ddy = (12 * u - 6) * (p0[2] - p1[2]) + (6 * u - 4) * t0[2] + (6 * u - 2) * t1[2]
				local turn = abs(dx * ddy - dy * ddx)
				if turn > 1e-9 then
					tightest = min(tightest, (dx * dx + dy * dy) ^ 1.5 / turn)
				end
			end
		end
	end
	return tightest
end

-- What the curves are drawn at, by spec and radius (throat.keyOf): worked out ahead for every throat the settings
-- can ask for (_tools\advanced_station_builder\make_throat_table.py writes throat_drawn.lua; it has to be written
-- anew after any change to the throats' shapes), and kept here for anything else once it has been searched.
-- (the loaded table itself, not a copy of it: it is large)
do
	local found, known = pcall(require, "advanced_station_builder::/stations/advanced_station_builder/throat_drawn.lua")
	throat.drawn = (found and type(known) == "table") and known or { }
end

-- The throat for a spec (see throat.ofStation) with the radius r set, in the throat's own frame: the result of
-- the layout code ({ edgeLists = ... }) and how long the throat is.
--
-- The radius set is the tightest curve of what is built, within RADIUS_MARGIN. Where the game wants several curves,
-- or a curve and a straight, in one piece of track, that piece turns tighter than the curves it is made from (a
-- turnout's two curves: by a third). So the curves are drawn wider than the radius set, by the least that makes
-- the tightest piece as wide as the radius set: found by halving, and kept for the next time the same station
-- and settings come.
function throat.build(spec, r, template)
	local gap = SWITCH_GAP
	local key = throat.keyOf(spec, r)
	local options = { template = template }
	-- (signals: the base game's path signal of the time; lib.build lists where they stand, lib.lastSignals)
	if spec.signals then
		options.signals = { model = "::/infrastructure/signal/signal_path_" .. ((spec.year or 2000) < 1950 and "a" or "c") .. ".con" }
	end
	-- what a passthrough track's way in is drawn at (see below)
	local passDrawn

	-- The tightest curve of the pieces that meet where a passthrough track's two ways in from the line tracks join,
	-- or where one line track splits into two that go on as passthrough tracks (math.huge if there is no such
	-- place).
	local function passTightest(result)
		local tightest = math.huge
		for _, m in ipairs(throat.lastPassNodes) do
			for _, list in ipairs(result.edgeLists) do
				for i = 1, #list.edges - 1, 2 do
					local p0, p1 = list.edges[i][1], list.edges[i + 1][1]
					if (abs(p0[1] - m) < 0.01 and abs(p0[2]) < 0.01) or (abs(p1[1] - m) < 0.01 and abs(p1[2]) < 0.01) then
						tightest = min(tightest, tightestOf({ edgeLists = { { edges = { list.edges[i], list.edges[i + 1] } } } }))
					end
				end
			end
		end
		return tightest
	end

	local function made(drawn, longer)
		-- (to six decimals: the fitting of the straights can tip over on less, so a layout has to be made from the
		-- very number its search made it from)
		drawn = tonumber(string.format("%.6f", drawn))
		throat.lastShort = 0
		-- (as steep as the switches and crossings leave room for)
		local steepest, probe, length = STEEPEST
		while true do
			probe, length = tracksOf(spec, drawn, gap, 0, r, 0, steepest, passDrawn)
			if steepest <= math.rad(8) or not crowded(probe, gap) then
				break
			end
			steepest = steepest - math.rad(2)
			throat.lastShort = 0
		end
		local extra = 0
		if longer and throat.lastShort > 0 and throat.lastShort <= LONGER_FOR_STRAIGHT then
			extra = throat.lastShort + 0.5
			length = length + extra
		end
		throat.lastStraights = { }
		local paths = tracksOf(spec, drawn, gap, -length, r, extra, steepest, passDrawn)
		throat.lastSteepest = steepest
		-- (a signal stands on the right of the trains it is for, with left-hand running too: the game sets the
		-- side of a signal and the way it faces with one flag, so a signal on the other side faces the other way)
		local built, result = pcall(lib.build, paths, options)
		if not built then
			error(result, 0)
		end
		local off = refit(result, throat.lastStraights, r * (1 - RADIUS_MARGIN))
		-- (the signals on the edges as refit left them)
		if spec.signals then
			lib.placeSignals(result)
		end
		throat.lastOff = off
		return result, length, tightestOf(result), off, passTightest(result)
	end

	local enough = r * (1 - RADIUS_MARGIN)
	local known = throat.drawn[key]
	local result, length, tightest
	if known then
		passDrawn = known[3]
		result, length, tightest = made(known[1], known[2])
		throat.lastDrawn, throat.lastLength, throat.lastTightest = known[1], length, tightest
		return result, length
	end
	-- A passthrough track's way in is one piece of track from switch to switch, which turns tighter than the curves
	-- it is drawn with (by about a tenth, more where it takes in a straight as well): it is drawn wider, by the least
	-- that makes it as wide as the track's top speed needs (spec.passRadius), found by halving.
	-- (searched up from `from` times the radius needed, with the other curves drawn at `drawn`)
	local function passSearch(from, drawn, longer)
		local need = spec.passRadius
		local function passes(f)
			-- (to six decimals, as kept in throat_drawn.lua)
			passDrawn = tonumber(string.format("%.6f", need * f))
			return select(5, made(drawn, longer)) >= need
		end
		if not passes(from) then
			local low, high = from, from * 1.25
			while not passes(high) and high < 3 do
				low, high = high, high * 1.25
			end
			for _ = 1, 7 do
				local middle = (low + high) / 2
				if passes(middle) then
					high = middle
				else
					low = middle
				end
			end
			passes(high)
		end
	end
	if spec.passRadius then
		passSearch(1, r, false)
	end
	-- The radius the other curves are drawn at, for the way in as it is now: the least that makes the tightest
	-- piece as wide as the radius set, then a little more for straights (see below).
	local function searchDrawn()
		local drawn, longer = r, false
		result, length, tightest = made(r)
		if tightest < enough then
			local low, high = r, r * 1.6
			local best = { made(high) }
			while best[3] < enough and high < r * 4 do
				low, high = high, high * 1.3
				best = { made(high) }
			end
			for _ = 1, 7 do
				local middle = (low + high) / 2
				local tried = { made(middle) }
				if tried[3] >= enough then
					high, best = middle, tried
				else
					low = middle
				end
			end
			drawn = high
		end
		-- A straight that is one piece of track with its curve fits its line better the wider the curve is drawn. Up to
		-- WIDER_FOR_STRAIGHT more is spent on that, in steps, and no more: the throat grows with it.
		local off
		result, length, tightest, off = made(drawn)
		-- (first of all a little more length, where that gets the run a node of its own)
		if off > STRAIGHT_OFF then
			local tried = { made(drawn, true) }
			if tried[3] >= enough and tried[4] < off - 0.02 then
				longer, off = true, tried[4]
			end
		end
		local step = 1
		while off > STRAIGHT_OFF and step <= 3 do
			local wider = drawn * (1 + WIDER_FOR_STRAIGHT * step / 3)
			local tried = { made(wider, longer) }
			if tried[3] >= enough and tried[4] < off - 0.02 then
				if tried[4] <= STRAIGHT_OFF or step == 3 then
					drawn = wider
					off = tried[4]
				end
			end
			step = step + 1
		end
		-- (the last one made is not always the one kept)
		result, length, tightest = made(drawn, longer)
		return drawn, longer
	end
	local drawn, longer = searchDrawn()
	-- The way in was searched with the other curves at the radius set; drawn wider they move it, and where it is one
	-- piece with a straight before it, that piece changes: searched again from there where it fell short, and the
	-- other curves after it, until both hold (a few rounds at most: six, as some throats of the Station Throat layout
	-- of Advanced Track Patterns, which shares this file, need more than three).
	for _ = 1, 6 do
		if not spec.passRadius or passTightest(result) >= spec.passRadius then
			break
		end
		passSearch(passDrawn / spec.passRadius, drawn, longer)
		drawn, longer = searchDrawn()
	end
	throat.drawn[key] = { drawn, longer, passDrawn }
	throat.lastDrawn, throat.lastLength, throat.lastTightest = drawn, length, tightest
	return result, length
end

-- A key for a spec and radius: everything the throat's shape depends on.
function throat.keyOf(spec, r)
	local groups = { }
	for _, g in ipairs(spec.groups) do
		groups[#groups + 1] = g[2] and string.format("%g/%g", g[1], g[2]) or string.format("%g", g[1])
	end
	local besides = (spec.besides and spec.besides[-1] and "R" or "") .. (spec.besides and spec.besides[1] and "L" or "")
	return string.format("%s%s%s, split %s, beside %s, %s, first %d, groups %s, radius %g%s",
		spec.lineTracks == 1 and "single " or "", spec.design ~= "parallel" and (spec.design .. " ") or "", spec.mode, tostring(spec.split), besides,
		spec.singleIsPassthrough and "passthrough" or "station", spec.firstSide, table.concat(groups, " "), r,
		spec.passRadius and string.format(", passthrough radius %.1f", spec.passRadius) or "")
end

-- Whether the throat settings ask for a throat this mod builds: which ends (1 none, 2 left, 3 right, 4 both).
function throat.ends(params)
	local which = tonumber(params.throat) or 1
	if which <= 1 then
		return { }
	end
	return ({ { }, { "left" }, { "right" }, { "left", "right" } })[which] or { }
end

-- The ends of a station that get a throat, in the station's coordinates: Left and Right are as seen from the side
-- the station is placed from, so they swap where it is placed by a building on its far side (layout.plan,
-- mirrored). A terminus has one at its open end only (Throat: None, Yes), the end away from its building.
function throat.endsOf(plan, params)
	local s = plan.settings
	if s.terminus then
		return (tonumber(params.throat) or 1) > 1 and { s.buildingPosition == layout.LEFT_END and "right" or "left" } or { }
	end
	local ends = throat.ends(params)
	if not plan.mirrored then
		return ends
	end
	local swapped = { }
	for i, which in ipairs(ends) do
		swapped[i] = which == "left" and "right" or "left"
	end
	return swapped
end

-- The station as a throat sees it: the pairs and single tracks across it in the station's own coordinates (x of
-- every track), and where the line meets it. Returns { units, mode, center, split, splitUnit, singleIsPassthrough }.
-- Units are { xs = { x } or { x1, x2 }, split = whether passthrough tracks lie between the two }.
function throat.stationOf(plan, params)
	local units, current = { }, nil
	for _, row in ipairs(plan.rows) do
		if row.kind == "track" then
			current = current or { xs = { }, split = false }
			current.xs[#current.xs + 1] = layout.ROW * row.row
			if #current.xs == 2 then
				units[#units + 1] = current
				current = nil
			end
		elseif row.kind == "free" then
			if current then
				current.split = true
			end
		elseif current then
			units[#units + 1] = current
			current = nil
		end
	end
	if current then
		units[#units + 1] = current
	end
	local view = {
		units = units,
		mirrored = plan.mirrored,
		trackType = plan.settings.trackType,
		design = layout.design(params, plan.settings.terminus),
	}
	local pass = layout.passthrough(plan)
	-- (the side the station is placed from is the near side, see layout.plan)
	local flip = ((tonumber(params.flip) or 1) == 2) ~= (plan.mirrored or false)
	local target
	if #pass == 2 then
		view.mode, view.center = "through", (pass[1] + pass[2]) / 2
	elseif #pass == 1 then
		view.mode, view.center, view.singleIsPassthrough = "merge", pass[1], true
	else
		local n = #units
		-- (a Directional throat gives each direction half of the station: the line meets its middle)
		if (tonumber(params.lineAt) or 1) == 2
			and (view.design ~= 1 or (tonumber(params.lineTracks) or 2) == 1) then
			target = flip and units[n] or units[1]
		elseif n % 2 == 1 then
			target = units[(n + 1) / 2]
		else
			local a, b = units[n / 2], units[n / 2 + 1]
			view.mode, view.center = "platform", (a.xs[#a.xs] + b.xs[1]) / 2
		end
		if target and #target.xs == 2 then
			view.mode, view.center = "pair", (target.xs[1] + target.xs[2]) / 2
		elseif target then
			view.mode, view.center = "merge", target.xs[1]
		end
	end
	view.target = target
	-- passthrough tracks between the two tracks of a pair: those two are the line's own
	for _, unit in ipairs(units) do
		if unit.split then
			view.splitUnit = unit
			view.split = abs(unit.xs[2] - view.center)
		end
	end
	-- With one track at the line's middle: the station tracks 5 m beside it (the pair around a passthrough track,
	-- or a single station track next to one outside the station) are fed by the line tracks themselves.
	view.besides = { }
	if view.mode == "merge" then
		for _, unit in ipairs(units) do
			for _, x in ipairs(unit.xs) do
				if abs(abs(x - view.center) - D) < 0.01 then
					view.besides[#view.besides + 1] = x
					if #unit.xs == 1 then
						view.besideUnit = unit
					end
				end
			end
		end
	end
	return view
end

-- The spec of the throat at one end of a station ("left": towards +y, "right": towards -y): the station seen from
-- the line, in the throat's frame (across: y to the left of a train heading for the station).
function throat.specOf(view, params, which)
	-- y in the throat's frame of a station x: at the left end the throat looks along -y, at the right one along +y
	local sgn = which == "left" and 1 or -1
	local groups = { }
	for _, unit in ipairs(view.units) do
		if unit ~= view.target and unit ~= view.splitUnit and unit ~= view.besideUnit then
			local g = { }
			for k, x in ipairs(unit.xs) do
				g[k] = sgn * (x - view.center)
			end
			table.sort(g)
			groups[#groups + 1] = g
		end
	end
	local besides = { }
	for _, x in ipairs(view.besides) do
		besides[sgn * (x > view.center and 1 or -1)] = true
	end
	local lineTracks = (tonumber(params.lineTracks) or 2) == 1 and 1 or 2
	-- (one line track: a fan to each side, laid out as a Directional throat behind a wye)
	local design = lineTracks == 1 and "directional"
		or ({ "directional", "fan", "parallel" })[view.design] or "fan"
	-- (with one line track, the wye that splits it lies on the way of passthrough tracks as well)
	-- (one line track and one passthrough track: it runs straight through, without a curve)
	local passing = (view.singleIsPassthrough and lineTracks == 2) or (lineTracks == 1 and view.mode == "through")
	-- (Signals: 1 none, 2 left-hand running, 3 right-hand running)
	local signals = tonumber(params.signals) or 1
	return {
		signals = (signals == 2 and "left") or (signals == 3 and "right") or nil,
		year = tonumber(params.year) or 2000,
		lineTracks = lineTracks,
		design = design,
		mode = view.mode,
		besides = besides,
		groups = groups,
		split = view.split,
		singleIsPassthrough = view.singleIsPassthrough,
		passRadius = passing and throat.topSpeedRadius(view.trackType) or nil,
		-- (the two sides of a throat start together: which comes first makes no difference)
		firstSide = 1,
		link = throat.LINK,
	}
end

-- The link pieces the game script lays once a station and its throats are built: { from = station track end,
-- to = throat track end } in the station's coordinates (layout.lua). Every station track has one at every end
-- with a throat.
function throat.linksOf(plan, params)
	local links = { }
	for _, which in ipairs(throat.endsOf(plan, params)) do
		local stationEnd = which == "left" and plan.yMax or plan.yMin
		local face = which == "left" and plan.yMax + throat.LINK or plan.yMin - throat.LINK
		for _, row in ipairs(plan.rows) do
			if row.kind == "track" then
				local x = layout.ROW * row.row
				links[#links + 1] = { from = { x, stationEnd, 0 }, to = { x, face, 0 } }
			end
		end
	end
	return links
end

-- Every passthrough track as one straight run from the last switch of a throat (or an open end) to the next, cut
-- into equal pieces of at most layout.MAX_PIECE. Where a throat's passthrough track met the station's, the node of
-- two pieces between them lay close to the throat's switch, nearer than the game keeps such a node (KEPT); in equal
-- pieces every node lies at least half of MAX_PIECE from the ends of the run. `edges`: the station's edge list
-- (passthrough tracks and throats, in the station's coordinates), returned with the runs in place of their pieces;
-- `signals` (optional): the positions of the throats' signals, which no node may lie nearer than SIGNAL_CLEAR to (a
-- signal is put on the piece it lies on, and the game refuses one right at a node).
local SIGNAL_CLEAR = 1.5
function throat.joinPassthrough(plan, edges, signals)
	local function key(x, y)
		return string.format("%.3f:%.3f", x, y)
	end
	local count = { }
	for i = 1, #edges do
		local k = key(edges[i][1][1], edges[i][1][2])
		count[k] = (count[k] or 0) + 1
	end
	local dropped = { }
	local added = { }
	for _, x in ipairs(layout.passthrough(plan)) do
		-- the pieces that lie on its line, straight along it: from y0 to y1 (y0 < y1)
		local on = { }
		for i = 1, #edges - 1, 2 do
			local a, b = edges[i], edges[i + 1]
			local function along(t)
				return abs(t[1]) <= 1e-6 * abs(t[2]) and abs(t[2]) > 0
			end
			if abs(a[1][1] - x) < 0.001 and abs(b[1][1] - x) < 0.001 and along(a[2]) and along(b[2]) then
				on[#on + 1] = { i, min(a[1][2], b[1][2]), max(a[1][2], b[1][2]) }
			end
		end
		-- the run: the station's pieces, and on from each end through every node where only two of these meet
		local lo, hi = plan.yMin, plan.yMax
		local function onwards(y, low)
			while count[key(x, y)] == 2 do
				local found
				for _, piece in ipairs(on) do
					if abs((low and piece[3] or piece[2]) - y) < 0.001 then
						found = piece
					end
				end
				if not found then
					break
				end
				y = low and found[2] or found[3]
			end
			return y
		end
		lo, hi = onwards(lo, true), onwards(hi, false)
		for _, piece in ipairs(on) do
			if piece[2] >= lo - 0.001 and piece[3] <= hi + 0.001 then
				dropped[piece[1]] = true
			end
		end
		-- the signals on this run
		local near = { }
		for _, p in ipairs(signals or { }) do
			if abs(p[1] - x) < 0.5 and p[2] > lo and p[2] < hi then
				near[#near + 1] = p[2]
			end
		end
		-- the nodes between the pieces: in equal steps, each moved off any signal to the side it lay on; with a
		-- piece then too long, one piece more
		local pieces = math.ceil((hi - lo) / layout.MAX_PIECE - 1e-9)
		local cuts
		for _ = 1, 4 do
			cuts = { }
			local fits = true
			for k = 1, pieces - 1 do
				local y = lo + (hi - lo) * k / pieces
				-- (each move goes the same way, so one round per signal at most; the margin: sy + 1.5 - sy can come
				-- out a hair under 1.5)
				local side
				for _ = 1, #near do
					local moved = false
					for _, sy in ipairs(near) do
						if abs(y - sy) < SIGNAL_CLEAR - 1e-6 then
							side = side or (y < sy and -1 or 1)
							y, moved = sy + side * SIGNAL_CLEAR, true
						end
					end
					if not moved then
						break
					end
				end
				cuts[k] = y
				if y - (cuts[k - 1] or lo) > layout.MAX_PIECE + 1e-9 then
					fits = false
				end
			end
			if fits and hi - (cuts[pieces - 1] or lo) <= layout.MAX_PIECE + 1e-9 then
				break
			end
			pieces = pieces + 1
		end
		-- (the ends exactly where the run's ends are: they have to meet the throats' switches in the very same place)
		local function at(k)
			if k == 0 then
				return lo
			elseif k == pieces then
				return hi
			end
			return tonumber(string.format("%.5f", cuts[k])) + 0.0
		end
		for k = 1, pieces do
			local y0, y1 = at(k - 1), at(k)
			added[#added + 1] = { { x, y0, 0 }, { 0, y1 - y0, 0 } }
			added[#added + 1] = { { x, y1, 0 }, { 0, y1 - y0, 0 } }
		end
	end
	local result = { }
	for i = 1, #edges - 1, 2 do
		if not dropped[i] then
			result[#result + 1] = edges[i]
			result[#result + 1] = edges[i + 1]
		end
	end
	for _, e in ipairs(added) do
		result[#result + 1] = e
	end
	return result
end

-- The edges of the throats of a station, in the station's coordinates (an edge list: two entries per edge,
-- { position, tangent }), and what was worked out for each end.
function throat.ofStation(plan, params)
	local edges, made = { }, { }
	local ends = throat.endsOf(plan, params)
	if #ends == 0 then
		return edges, made
	end
	local s = plan.settings
	local view = throat.stationOf(plan, params)
	local r = throat.radii[math.max(1, math.min(#throat.radii, math.floor(tonumber(params.asbThroatRadius) or 1)))]
	local template = param_util.getRailTrackTypes(s.catenary == 2)[s.trackType]
	for _, which in ipairs(ends) do
		local spec = throat.specOf(view, params, which)
		local result, length = throat.build(spec, r, template)
		made[#made + 1] = { which = which, spec = spec, length = length, result = result, signals = { } }
		-- the throat's frame in the station's: x (towards the station) is -y at the left end, +y at the right one
		local face = which == "left" and plan.yMax + throat.LINK or plan.yMin - throat.LINK
		local function place(p)
			if which == "left" then
				return { view.center + p[2], face - p[1], p[3] }
			end
			return { view.center - p[2], face + p[1], p[3] }
		end
		local function turn(t)
			if which == "left" then
				return { t[2], -t[1], t[3] }
			end
			return { -t[2], t[1], t[3] }
		end
		for _, list in ipairs(result.edgeLists) do
			for _, e in ipairs(list.edges) do
				edges[#edges + 1] = { place(e[1]), turn(e[2]) }
			end
		end
		-- (the signals of this throat, from the build just made)
		if spec.signals then
			for _, signal in ipairs(lib.lastSignals) do
				local list = made[#made].signals
				list[#list + 1] = {
					position = place(signal.position),
					heading = turn(signal.heading),
					oneWay = signal.oneWay,
					rightOfTrain = true,
					model = signal.model,
				}
			end
		end
	end
	return edges, made
end

-- The signals of the throats of a station, in the station's coordinates: { position, heading (the way the trains
-- it is for run), oneWay, rightOfTrain, model } (signals.lua puts them on the built track).
function throat.signalsOf(plan, params)
	local list = { }
	-- (Signals: None; the throats are not worked out for nothing)
	if (tonumber(params.signals) or 1) <= 1 then
		return list
	end
	local _, made = throat.ofStation(plan, params)
	for _, m in ipairs(made) do
		for _, signal in ipairs(m.signals) do
			list[#list + 1] = signal
		end
	end
	return list
end

return throat
