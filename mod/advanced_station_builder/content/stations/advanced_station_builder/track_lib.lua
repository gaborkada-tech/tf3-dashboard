-- A copy of the geometry toolkit of Advanced Track Patterns (its lib.lua, revision 3), so that this mod does not
-- need that one. Changes belong in both.
--
-- Geometry toolkit of Advanced Track Patterns: tracks are described as paths of straights and circular arcs with a height
-- profile, and written out as the edge lists a construction returns.
--
-- Conventions: x runs along the pattern, y to the left of it, headings are in radians counter-clockwise from +x,
-- a positive arc angle or lateral shift is to the left. Stations (s) are meters along a path from its start.

local lib = { }

local sin, cos, tan, acos = math.sin, math.cos, math.tan, math.acos
local abs, sqrt, floor, ceil, max, min, pi = math.abs, math.sqrt, math.floor, math.ceil, math.max, math.min, math.pi
local atan2 = math.atan2 or math.atan

-- longest edge written for a straight or an arc, and the largest angle one arc edge may cover
local MAX_EDGE_LENGTH = 160
local MAX_EDGE_ANGLE = math.rad(30)
-- stations that only refine the shape are dropped when they come closer than this to another station
local MIN_EDGE_LENGTH = 4
-- nodes closer than this are the same node
local NODE_TOLERANCE = 0.03
-- a track has no node of its own closer than this beside another track (half a track spacing, 2.5 m, works in the game)
local TRACK_CLEARANCE = 2.42
-- ... and none closer than this to a track that does not run parallel to it, as the two tracks behind a switch.
-- The game does not keep such a node: it joins the two edges at it and cuts the track anew further on (in the
-- proposals logged on 2026-10-07 it took out nodes 2.5 m beside the other track and kept those 5 m beside a
-- parallel one; where it cut anew, the tracks were 6.3 m apart). That alone does no harm, but the signals of a
-- layout are given by the number of their edge, and the game loses count when it re-cuts: a signal on two edges
-- ("Construction Not Possible"), on the wrong one, or beyond the last one (a crash). So the layouts hand over
-- only edges the game leaves alone.
local SWITCH_CLEARANCE = 6.5
-- Two tracks whose directions differ by less than this (the sine of the angle) run parallel. It has to be next to
-- nothing: where a turnout ends beside the track it leads to, the game kept the node at the very end of its
-- curve (5.00 m beside the other track) and took out one that lay 0.8 m before it (2026-10-07).
local PARALLEL = 0.0005
local JUNCTION_REACH = 48
lib.JUNCTION_REACH = JUNCTION_REACH

-- how far a signal stands from the end of the track it guards, or before the place a waiting train must keep clear
lib.SIGNAL_INSET = 5
-- A signal stands where its track is this far from the one it is about to meet (from middle to middle): what a
-- waiting train needs to stay clear of a train on the other track, and a little more.
lib.SIGNAL_CLEAR = 3.5
-- How far from the open end of a track a signal stands that guards that end: where the game's own signal tool
-- snaps to at a track end (signals set by hand and read from the log: 4.98, 5.00, 5.09 m).
lib.SIGNAL_END = 5
-- The post of a signal stands this far beside the middle of its track (the collider of the base game's signal
-- models reaches from 2.1 to 2.9 m), and no other track may have its middle closer to the post than the second
-- measure: tracks 5 m apart leave just that.
lib.SIGNAL_POST = 2.5
lib.SIGNAL_POST_CLEAR = 1.9
-- A signal is for the trains that have it on their right: an edge object on the right of its edge (left = false)
-- for those running the way the edge does, one on the left for those running against it. (As in Transport Fever 2;
-- if the game turns out to have it the other way round, this is the one place to change.)
lib.SIGNAL_RIGHT_OF_TRAIN = true

local Path = { }
Path.__index = Path

-- A new, empty path starting at (x, y) with heading h at the height z.
function lib.newPath(x, y, h, z)
	return setmetatable({
		prims = { },
		len = 0,
		x = x, y = y, h = h,
		z = z or 0,
		ramps = { },
		spans = { },
		marks = { },
		signals = { },
	}, Path)
end

function Path:straight(length)
	if length > 1e-6 then
		self.prims[#self.prims + 1] = { s0 = self.len, len = length, x = self.x, y = self.y, h = self.h }
		self.x = self.x + length * cos(self.h)
		self.y = self.y + length * sin(self.h)
		self.len = self.len + length
	end
	return self
end

function Path:arc(radius, angle)
	if abs(angle) > 1e-9 then
		local sgn = angle > 0 and 1 or -1
		local cx = self.x - sgn * radius * sin(self.h)
		local cy = self.y + sgn * radius * cos(self.h)
		self.prims[#self.prims + 1] = {
			s0 = self.len, len = radius * abs(angle), x = self.x, y = self.y, h = self.h,
			r = radius, sgn = sgn, cx = cx, cy = cy,
		}
		self.h = self.h + angle
		self.x = cx + sgn * radius * sin(self.h)
		self.y = cy - sgn * radius * cos(self.h)
		self.len = self.len + radius * abs(angle)
	end
	return self
end

-- A track moves sideways the way a turnout leads to a parallel track: it turns away, runs straight and turns back.
-- The angle it turns away by is the one that two arcs need for a move by one standard track spacing; a wider
-- move makes the straight between the arcs longer, not the angle steeper.
lib.TURNOUT_SHIFT = 5

-- Angle of each of the two opposite arcs that move a track sideways by the distance d.
function lib.shiftAngle(radius, d)
	local width = abs(d)
	if width >= 1.5 * lib.TURNOUT_SHIFT then
		width = lib.TURNOUT_SHIFT
	end
	-- (A move only a little wider than the standard one is made by the arcs alone, a little steeper: its straight
	-- would be too short to stand between the arcs, and the two tracks of a scissors crossover would still lie
	-- on each other's ground where it ends.)
	return acos(max(-1, 1 - width / (2 * radius)))
end

-- Length of the straight between those two arcs.
function lib.shiftStraight(radius, d)
	local a = lib.shiftAngle(radius, d)
	return max(0, (abs(d) - 2 * radius * (1 - cos(a))) / sin(a))
end

-- Length along the track that such a sideways move takes.
function lib.shiftLength(radius, d)
	local a = lib.shiftAngle(radius, d)
	return 2 * radius * sin(a) + lib.shiftStraight(radius, d) * cos(a)
end

-- Length along a track from a switch to where the track curving away from it is the distance d beside it.
function lib.clearLength(radius, d)
	return radius * acos(max(-1, 1 - d / radius))
end

-- Moves the track sideways by d (to the left if positive), keeping its heading.
function Path:shift(radius, d)
	local a = lib.shiftAngle(radius, d)
	local sgn = d >= 0 and 1 or -1
	return self:arc(radius, sgn * a):straight(lib.shiftStraight(radius, d)):arc(radius, -sgn * a)
end

function Path:endPose()
	return self.x, self.y, self.h
end

-- Position and heading at the station s.
function Path:pose(s)
	local prims = self.prims
	local p = prims[#prims]
	for i = 1, #prims do
		if s <= prims[i].s0 + prims[i].len then
			p = prims[i]
			break
		end
	end
	local u = s - p.s0
	if not p.r then
		return p.x + u * cos(p.h), p.y + u * sin(p.h), p.h
	end
	local h = p.h + p.sgn * u / p.r
	return p.cx + p.sgn * p.r * sin(h), p.cy - p.sgn * p.r * cos(h), h
end

-- Length a ramp needs to climb dz at the gradient grade, with rounded ends of the length lv.
function lib.rampLength(dz, grade, lv)
	return abs(dz) / grade + lv
end

-- Changes the height to z1 between the stations s0 and s1: a constant gradient with rounded ends of the length lv.
-- Ramps have to be added in the order of their stations.
function Path:ramp(s0, s1, z1, lv)
	local z0 = self:height(s0)
	lv = min(lv, (s1 - s0) / 2)
	self.ramps[#self.ramps + 1] = { s0 = s0, s1 = s1, z0 = z0, z1 = z1, lv = lv, g = (z1 - z0) / (s1 - s0 - lv) }
	return self
end

-- Height and gradient at the station s.
function Path:height(s)
	local z = self.z
	for i = 1, #self.ramps do
		local r = self.ramps[i]
		if s <= r.s0 then
			return z, 0
		end
		if s < r.s1 then
			local u = s - r.s0
			if u < r.lv then
				return r.z0 + r.g * u * u / (2 * r.lv), r.g * u / r.lv
			end
			local w = r.s1 - s
			if w < r.lv then
				return r.z1 - r.g * w * w / (2 * r.lv), r.g * w / r.lv
			end
			return r.z0 + r.g * (u - r.lv / 2), r.g
		end
		z = r.z1
	end
	return z, 0
end

-- Makes the track between the stations s0 and s1 a "BRIDGE" or a "TUNNEL", whatever its height.
function Path:span(s0, s1, kind)
	self.spans[#self.spans + 1] = { s0 = max(0, s0), s1 = min(self.len, s1), kind = kind }
	return self
end

-- Puts a node at the station s, for another track to join there.
function Path:mark(s)
	self.marks[#self.marks + 1] = s
	return self
end

-- Ends a piece of track at the station s, with nothing joining there: for a last piece of a given length before
-- an open end. (Unlike a mark it is no switch or crossing to the placing of the other joints.)
function Path:joint(s)
	self.joints = self.joints or { }
	self.joints[#self.joints + 1] = s
	return self
end

-- A signal at the station s, for trains that run along the path (forward) or against it. A one-way signal cannot
-- be passed from behind; a track used in both directions needs two-way ones. Only built if signals are asked for
-- (opts.signals of lib.build).
-- slide: 1 or -1 if the signal may be moved on along the path, or back, to where its post has room beside the
-- track (see lib.SIGNAL_POST).
-- postClear: more room than lib.SIGNAL_POST_CLEAR for the post, where the track beside it is a piece that does
-- not follow its path exactly (a turnout and what follows in one piece).
function Path:signal(s, forward, oneWay, slide, postClear)
	self.signals[#self.signals + 1] = { s = s, forward = forward, oneWay = oneWay, slide = slide, postClear = postClear }
	return self
end

-- Station of the point (px, py) on a path that is one straight.
function Path:stationOf(px, py)
	local p = self.prims[1]
	return (px - p.x) * cos(p.h) + (py - p.y) * sin(p.h)
end

-- A straight track on the line through (x, y) with the heading h. The points it has to reach are collected first
-- (line:at), then line:path makes the track from the first to the last of them, with a node at each one between.
local Line = { }
Line.__index = Line

function lib.newLine(x, y, h)
	return setmetatable({ x = x, y = y, h = h, stations = { }, extent = { } }, Line)
end

-- Station of a point on the line.
function Line:stationOf(px, py)
	return (px - self.x) * cos(self.h) + (py - self.y) * sin(self.h)
end

-- The track gets a node at this point.
function Line:at(px, py)
	local s = self:stationOf(px, py)
	self.stations[#self.stations + 1] = s
	return s
end

-- The track reaches at least to this station, without a node there.
function Line:reach(s)
	self.extent[#self.extent + 1] = s
	return self
end

function Line:path(before, after)
	local s0, s1 = math.huge, -math.huge
	for i = 1, #self.stations do
		s0 = min(s0, self.stations[i])
		s1 = max(s1, self.stations[i])
	end
	for i = 1, #self.extent do
		s0 = min(s0, self.extent[i])
		s1 = max(s1, self.extent[i])
	end
	s0 = s0 - (before or 0)
	s1 = s1 + (after or 0)
	local path = lib.newPath(self.x + s0 * cos(self.h), self.y + s0 * sin(self.h), self.h):straight(s1 - s0)
	for i = 1, #self.stations do
		path:mark(self.stations[i] - s0)
	end
	return path
end

local function normalizeAngle(a)
	a = a % (2 * pi)
	if a > pi then
		a = a - 2 * pi
	end
	return a
end

lib.normalizeAngle = normalizeAngle

-- The arc of the given radius that leads from the line through (ax, ay) with the heading ha onto the line through
-- (bx, by) with the heading hb: returns where it starts on the first and ends on the second line, and its angle.
function lib.fillet(ax, ay, ha, bx, by, hb, radius)
	local turn = normalizeAngle(hb - ha)
	local uax, uay, ubx, uby = cos(ha), sin(ha), cos(hb), sin(hb)
	local denom = uax * uby - uay * ubx
	if abs(denom) < 1e-9 then
		return nil
	end
	local t = ((bx - ax) * uby - (by - ay) * ubx) / denom
	local ix, iy = ax + t * uax, ay + t * uay
	local tangent = radius * tan(abs(turn) / 2)
	return {
		x0 = ix - tangent * uax, y0 = iy - tangent * uay,
		x1 = ix + tangent * ubx, y1 = iy + tangent * uby,
		h0 = ha, turn = turn, radius = radius,
	}
end

-- The fillet as a path.
function lib.filletPath(f)
	return lib.newPath(f.x0, f.y0, f.h0):arc(f.radius, f.turn)
end

-- Station on the arc p of a point on its circle, nil if the point is outside of the arc.
local function arcStation(p, px, py)
	local a = atan2(p.sgn * (px - p.cx), -p.sgn * (py - p.cy))
	local du = (p.sgn * (a - p.h)) % (2 * pi)
	if du > 2 * pi - 1e-7 then
		du = 0
	end
	local u = du * p.r
	if u > p.len + 1e-6 then
		return nil
	end
	return u
end

local function lineStation(p, px, py)
	local u = (px - p.x) * cos(p.h) + (py - p.y) * sin(p.h)
	if u < -1e-6 or u > p.len + 1e-6 then
		return nil
	end
	return u
end

-- Candidate points where the lines or circles of two path pieces meet.
local function meetingPoints(a, b)
	local points = { }
	if not a.r and not b.r then
		local uax, uay, ubx, uby = cos(a.h), sin(a.h), cos(b.h), sin(b.h)
		local denom = uax * uby - uay * ubx
		if abs(denom) > 1e-9 then
			local t = ((b.x - a.x) * uby - (b.y - a.y) * ubx) / denom
			points[1] = { a.x + t * uax, a.y + t * uay }
		end
	elseif a.r and b.r then
		local dx, dy = b.cx - a.cx, b.cy - a.cy
		local d = sqrt(dx * dx + dy * dy)
		if d > 1e-9 and d <= a.r + b.r and d >= abs(a.r - b.r) then
			local along = (a.r * a.r - b.r * b.r + d * d) / (2 * d)
			local across = sqrt(max(0, a.r * a.r - along * along))
			local ex, ey = dx / d, dy / d
			points[1] = { a.cx + along * ex - across * ey, a.cy + along * ey + across * ex }
			points[2] = { a.cx + along * ex + across * ey, a.cy + along * ey - across * ex }
		end
	else
		local l, c = a, b
		if a.r then
			l, c = b, a
		end
		local ux, uy = cos(l.h), sin(l.h)
		local fx, fy = l.x - c.cx, l.y - c.cy
		local bq = fx * ux + fy * uy
		local disc = bq * bq - (fx * fx + fy * fy - c.r * c.r)
		if disc >= 0 then
			local root = sqrt(disc)
			points[1] = { l.x + (-bq - root) * ux, l.y + (-bq - root) * uy }
			points[2] = { l.x + (-bq + root) * ux, l.y + (-bq + root) * uy }
		end
	end
	return points
end

-- Where two paths cross each other in plan: a list of { sa, sb }, the stations on both. Places where they only
-- touch, as at a switch, do not count.
function lib.intersections(a, b)
	local result = { }
	for i = 1, #a.prims do
		for j = 1, #b.prims do
			local pa, pb = a.prims[i], b.prims[j]
			local points = meetingPoints(pa, pb)
			for k = 1, #points do
				local px, py = points[k][1], points[k][2]
				local ua = pa.r and arcStation(pa, px, py) or (not pa.r and lineStation(pa, px, py))
				local ub = pb.r and arcStation(pb, px, py) or (not pb.r and lineStation(pb, px, py))
				if ua and ub then
					local sa, sb = pa.s0 + ua, pb.s0 + ub
					local _, _, ha = a:pose(sa)
					local _, _, hb = b:pose(sb)
					local known = false
					for m = 1, #result do
						if abs(result[m].sa - sa) < 0.05 and abs(result[m].sb - sb) < 0.05 then
							known = true
						end
					end
					if not known and abs(sin(ha - hb)) > 0.035 then
						result[#result + 1] = { sa = sa, sb = sb }
					end
				end
			end
		end
	end
	table.sort(result, function(m, n) return m.sa < n.sa end)
	return result
end

-- Puts a node on both tracks wherever two of the given paths cross on the level. Returns the angles the tracks
-- cross at (between 0 and a right angle), one for each crossing.
function lib.markCrossings(paths)
	local angles = { }
	for i = 1, #paths do
		for j = i + 1, #paths do
			local hits = lib.intersections(paths[i], paths[j])
			for k = 1, #hits do
				paths[i]:mark(hits[k].sa)
				paths[j]:mark(hits[k].sb)
				local _, _, ha = paths[i]:pose(hits[k].sa)
				local _, _, hb = paths[j]:pose(hits[k].sb)
				angles[#angles + 1] = acos(min(1, abs(cos(ha - hb))))
			end
		end
	end
	return angles
end

-- The game can make a crossing of two tracks a double slip switch if they cross at an angle between these two
-- (::/gui/entity_window/view_manager_util.tl, baseNodeCanToggleDoubleSlipSwitch).
lib.SLIP_MIN_ANGLE = 0.05
lib.SLIP_MAX_ANGLE = math.rad(22)

function lib.canBeSlip(angle)
	return angle > lib.SLIP_MIN_ANGLE and angle < lib.SLIP_MAX_ANGLE
end

-- Station inside a ramp where the height is z, found by bisection.
local function rampStationAt(path, ramp, z)
	local lo, hi = ramp.s0, ramp.s1
	local rising = ramp.z1 > ramp.z0
	for _ = 1, 40 do
		local mid = (lo + hi) / 2
		if (path:height(mid) < z) == rising then
			lo = mid
		else
			hi = mid
		end
	end
	return (lo + hi) / 2
end

-- Distance of the point (px, py) from a path, and the station of the nearest point of the path.
local function distanceTo(path, px, py)
	local best, bestStation = math.huge, 0
	for i = 1, #path.prims do
		local p = path.prims[i]
		local u
		if p.r then
			local a = atan2(p.sgn * (px - p.cx), -p.sgn * (py - p.cy))
			u = ((p.sgn * (a - p.h)) % (2 * pi)) * p.r
			if u > p.len then
				-- beside the arc: its nearer end
				local ex, ey = path:pose(p.s0 + p.len)
				local toEnd = (px - ex) * (px - ex) + (py - ey) * (py - ey)
				local toStart = (px - p.x) * (px - p.x) + (py - p.y) * (py - p.y)
				u = toEnd < toStart and p.len or 0
			end
		else
			u = min(max((px - p.x) * cos(p.h) + (py - p.y) * sin(p.h), 0), p.len)
		end
		local x, y = path:pose(p.s0 + u)
		local dist = sqrt((px - x) * (px - x) + (py - y) * (py - y))
		if dist < best then
			best, bestStation = dist, p.s0 + u
		end
	end
	return best, bestStation
end

-- All stations of a path where an edge has to end, in order. crowded(s) tells whether a node at the station s
-- would lie on the ground of another track.
local function stationsOf(path, opts, crowded)
	local hard = { 0, path.len }
	for i = 1, #path.marks do
		hard[#hard + 1] = path.marks[i]
	end
	for i = 1, path.joints and #path.joints or 0 do
		hard[#hard + 1] = path.joints[i]
	end
	table.sort(hard)

	local stations = { }
	for i = 1, #hard do
		local s = min(max(hard[i], 0), path.len)
		if #stations == 0 or s - stations[#stations] > 0.01 then
			stations[#stations + 1] = s
		end
	end

	-- where a straight or an arc ends
	for i = 2, #path.prims do
		local s = path.prims[i].s0
		-- right beside a node that is there anyway, as where a crossing falls next to the end of a curve, the
		-- edge from that node takes the short rest along
		local known = false
		for k = 1, #stations do
			if abs(stations[k] - s) < MIN_EDGE_LENGTH then
				known = true
				break
			end
		end
		-- (path.joinTail: a path that ends within that many meters behind its last curve has no joint there: its
		-- end is one piece of track with the curve)
		if path.joinTail and path.len - s < path.joinTail then
			known = true
		end
		-- beside another track, the node moves on to where the track is clear of it
		local limit = path.len
		for k = 1, #stations do
			if stations[k] > s then
				limit = min(limit, stations[k])
			end
		end
		local moved = false
		local from = s
		-- (not past the place where the next piece of the path starts: that place gets its own turn, and where a
		-- turnout ends, it is the one place right beside the other track that is clear)
		local nextPiece = path.prims[i + 1] and path.prims[i + 1].s0 or path.len
		while not known and crowded(s, moved) do
			s = s + 0.5
			moved = true
			known = s > limit - MIN_EDGE_LENGTH or s > nextPiece - 0.25
		end
		if not known and path.joinTail and path.len - s < path.joinTail then
			-- (moved on to a few meters before the end of such a path: none either)
			known, moved = true, false
		end
		if known and moved then
			-- No room ahead: the track runs up to a switch there. Then the node moves back instead, to where the
			-- track is still clear of the one it is about to meet.
			local floor0 = 0
			for k = 1, #stations do
				if stations[k] < from then
					floor0 = max(floor0, stations[k])
				end
			end
			s = from - 0.5
			while s > floor0 + MIN_EDGE_LENGTH and crowded(s, true) do
				s = s - 0.5
			end
			known = s <= floor0 + MIN_EDGE_LENGTH
		end
		if not known then
			stations[#stations + 1] = s
		end
	end

	-- stations that may move a little: where a bridge or tunnel starts and ends, and what refines the height profile
	local soft = { }
	-- A turnout to a track far to the side is an arc, a straight and an arc back. Its two bends lie beside the
	-- tracks it joins and get no node, but the middle of the straight is clear of both from a spacing of 13 m: a
	-- node there keeps the whole turnout from being one edge, which could not follow it well.
	for i = 2, #path.prims - 1 do
		local p = path.prims[i]
		if not p.r and path.prims[i - 1].r and path.prims[i + 1].r and p.len > 2 * MIN_EDGE_LENGTH then
			soft[#soft + 1] = p.s0 + p.len / 2
		end
	end
	for i = 1, #path.spans do
		-- A bridge or tunnel has to start and end somewhere: where its end would lie beside another track, it is
		-- made longer by as much as it takes to end where the track is clear (if there is such a place nearby).
		local ends = { path.spans[i].s0, path.spans[i].s1 }
		for e = 1, 2 do
			local s = ends[e]
			local step = e == 1 and -1 or 1
			local moved = 0
			while moved < 120 and s + step > 0 and s + step < path.len and crowded(s, true) do
				s = s + step
				moved = moved + 1
			end
			if not crowded(s, true) then
				ends[e] = s
			end
			-- (it gets its node in any case: a track that is not on its bridge would be worse than a node the
			-- game moves)
			local known = false
			for k = 1, #stations do
				if abs(stations[k] - ends[e]) < MIN_EDGE_LENGTH then
					known = true
				end
			end
			if not known and ends[e] > 0 and ends[e] < path.len then
				stations[#stations + 1] = ends[e]
			end
		end
		path.spans[i].s0, path.spans[i].s1 = min(path.spans[i].s0, ends[1]), max(path.spans[i].s1, ends[2])
	end
	for i = 1, #path.ramps do
		local r = path.ramps[i]
		soft[#soft + 1] = r.s0
		soft[#soft + 1] = r.s0 + r.lv
		soft[#soft + 1] = r.s1 - r.lv
		soft[#soft + 1] = r.s1
		local levels = { opts.bridgeAbove, opts.tunnelBelow and -opts.tunnelBelow }
		for k = 1, 2 do
			local level = levels[k]
			if level and (r.z0 - level) * (r.z1 - level) < 0 then
				soft[#soft + 1] = rampStationAt(path, r, level)
			end
		end
	end
	for i = 1, #soft do
		local s = soft[i]
		-- (not beside another track either: there the edge from the switch has to reach through)
		local free = s > 0 and s < path.len and not crowded(s, true)
		for k = 1, #stations do
			if abs(stations[k] - s) < MIN_EDGE_LENGTH then
				free = false
				break
			end
		end
		if free then
			stations[#stations + 1] = s
		end
	end
	table.sort(stations)

	-- split what is still too long for one edge
	local result = { }
	for i = 1, #stations - 1 do
		local a, b = stations[i], stations[i + 1]
		-- how far the track turns between the two
		local turn = 0
		for k = 1, #path.prims do
			local p = path.prims[k]
			local overlap = min(b, p.s0 + p.len) - max(a, p.s0)
			if p.r and overlap > 0 then
				turn = turn + overlap / p.r
			end
		end
		local n = max(1, ceil(max((b - a) / MAX_EDGE_LENGTH, turn / MAX_EDGE_ANGLE) - 1e-6))
		result[#result + 1] = a
		for k = 1, n - 1 do
			local s = a + (b - a) * k / n
			if not crowded(s, true) then
				result[#result + 1] = s
			end
		end
	end
	result[#result + 1] = stations[#stations]
	return result
end

-- An edge is a curve between its two ends that leaves each in a given direction; how far it follows that direction
-- before it turns is set by the length of the tangent there. For one straight or one arc, tangents as long as the
-- edge fit well. An edge over several pieces of a path (the two arcs of a turnout that the game wants in one
-- edge, see SWITCH_CLEARANCE) comes out tighter than its arcs that way: across a turnout's S, a third tighter.
-- So for those the two tangent lengths are tried out, and the pair taken that keeps the edge closest to the path.
-- Returns the two lengths as factors of the edge's length.
local TANGENT_FACTORS = { 0.8, 0.9, 1.0, 1.1, 1.2, 1.3, 1.4, 1.5 }

local function fitTangents(path, a, b)
	local spans = false
	for i = 2, #path.prims do
		local s = path.prims[i].s0
		if s > a + 0.01 and s < b - 0.01 then
			spans = true
		end
	end
	if not spans then
		return 1, 1
	end
	local length = b - a
	local x0, y0, h0 = path:pose(a)
	local x1, y1, h1 = path:pose(b)
	local best, best0, best1 = math.huge, 1, 1
	for i = 1, #TANGENT_FACTORS do
		for j = 1, #TANGENT_FACTORS do
			local k0, k1 = TANGENT_FACTORS[i], TANGENT_FACTORS[j]
			local mx0, my0 = length * k0 * cos(h0), length * k0 * sin(h0)
			local mx1, my1 = length * k1 * cos(h1), length * k1 * sin(h1)
			local worst = 0
			for n = 1, 11 do
				local u = n / 12
				local c00, c10 = 2 * u ^ 3 - 3 * u ^ 2 + 1, u ^ 3 - 2 * u ^ 2 + u
				local c01, c11 = -2 * u ^ 3 + 3 * u ^ 2, u ^ 3 - u ^ 2
				local off = distanceTo(path, c00 * x0 + c10 * mx0 + c01 * x1 + c11 * mx1,
					c00 * y0 + c10 * my0 + c01 * y1 + c11 * my1)
				worst = max(worst, off)
			end
			-- (of two that fit alike, the one nearer to plain tangents)
			worst = worst + 0.002 * (abs(k0 - 1) + abs(k1 - 1))
			if worst < best then
				best, best0, best1 = worst, k0, k1
			end
		end
	end
	return best0, best1
end

local function kindOf(path, a, b, opts)
	local mid = (a + b) / 2
	for i = 1, #path.spans do
		if mid > path.spans[i].s0 and mid < path.spans[i].s1 then
			return path.spans[i].kind
		end
	end
	-- (a path marked plain stays on the ground, on an embankment or in a cutting, whatever its height)
	if path.plain then
		return "NORMAL"
	end
	local za, zb = path:height(a), path:height(b)
	if opts.bridgeAbove and min(za, zb) >= opts.bridgeAbove - 1e-6 then
		return "BRIDGE"
	end
	if opts.tunnelBelow and max(za, zb) <= -opts.tunnelBelow + 1e-6 then
		return "TUNNEL"
	end
	return "NORMAL"
end

-- Writes the paths out as the result of a construction.
-- opts.template: track type; opts.bridge, opts.tunnel: bridge and tunnel type;
-- opts.bridgeAbove, opts.tunnelBelow: heights from which a track is put on a bridge or in a tunnel by itself;
-- opts.incline: gradient of the whole pattern along x; opts.mirror: swap left and right.
local function build(paths, opts, probing)
	local my = opts.mirror and -1 or 1
	local incline = opts.incline or 0

	local cells = { }
	local quantum = 2 * NODE_TOLERANCE
	local function nodeAt(x, y, z)
		local ix, iy, iz = floor(x / quantum + 0.5), floor(y / quantum + 0.5), floor(z / quantum + 0.5)
		for dx = -1, 1 do
			for dy = -1, 1 do
				for dz = -1, 1 do
					local n = cells[(ix + dx) .. ":" .. (iy + dy) .. ":" .. (iz + dz)]
					if n and abs(n[1] - x) < NODE_TOLERANCE and abs(n[2] - y) < NODE_TOLERANCE and abs(n[3] - z) < NODE_TOLERANCE then
						return n
					end
				end
			end
		end
		local n = { x, y, z, edges = { } }
		cells[ix .. ":" .. iy .. ":" .. iz] = n
		return n
	end

	-- every edge: its kind and length, and for both ends the node and the direction of the track there
	local records = { }
	-- The game takes two tracks that overlap without meeting in a node for a collision. Tracks leaving a switch
	-- overlap until they are far enough apart, so a track gets no node of its own while it is that close beside
	-- another one: the edge from the switch reaches to where it is clear.
	-- (Where a straight or an arc of the path ends right on another track, the two meet there, as the tracks of a
	-- scissors crossover do in its middle: that is no crowding. `anywhere` is for places that are not such an end.)
	local function crowdedOn(path)
		-- The game also joins a piece of track that leaves a switch or crossing with the piece behind it when it
		-- is short (every piece under 40.1 m behind a switch and under 34.1 m behind a crossing is joined, every
		-- one from 43.6 m kept, whatever the curve and whatever lay beside it). So no node of two edges within JUNCTION_REACH of a switch or crossing, along the track: the marks
		-- of the path, and its ends where they lie on another path.
		local junctions = { }
		for i = 1, #path.marks do
			junctions[#junctions + 1] = path.marks[i]
		end
		local ends = { 0, path.len }
		for e = 1, 2 do
			local ex, ey = path:pose(ends[e])
			local ez = path:height(ends[e])
			for k = 1, #paths do
				local other = paths[k]
				if other ~= path then
					local dist, station = distanceTo(other, ex, ey)
					if dist < NODE_TOLERANCE and abs(other:height(station) - ez) < 1 then
						junctions[#junctions + 1] = ends[e]
						break
					end
				end
			end
		end
		return function(s, anywhere)
			for i = 1, #junctions do
				local away = abs(s - junctions[i])
				if away > NODE_TOLERANCE and away < JUNCTION_REACH then
					return true
				end
			end
			local x, y, h = path:pose(s)
			local z = path:height(s)
			for k = 1, #paths do
				local other = paths[k]
				if other ~= path then
					local dist, station = distanceTo(other, x, y)
					if (anywhere or dist > NODE_TOLERANCE) and dist < SWITCH_CLEARANCE and abs(other:height(station) - z) < 1 then
						if dist < TRACK_CLEARANCE then
							return true
						end
						local _, _, otherHeading = other:pose(station)
						if abs(sin(h - otherHeading)) > PARALLEL then
							return true
						end
					end
				end
			end
			return false
		end
	end

	for i = 1, #paths do
		local path = paths[i]
		local stations = stationsOf(path, opts, crowdedOn(path))
		for k = 1, #stations - 1 do
			local a, b = stations[k], stations[k + 1]
			-- pieces: which stretch of which path the edge is, how far behind the edge's first node it starts, and
			-- whether it runs the way the path does (an edge joined from two has two pieces)
			local record = {
				kind = kindOf(path, a, b, opts),
				length = b - a,
				pieces = { { path = path, a = a, b = b, start = 0, along = true } },
			}
			local ends = { a, b }
			local reach = { fitTangents(path, a, b) }
			if reach[1] ~= 1 or reach[2] ~= 1 then
				-- (its curve does not run evenly along the path: kept to find where on it a signal stands)
				record.fit = { }
			end
			for e = 1, 2 do
				local x, y, h = path:pose(ends[e])
				local z, grade = path:height(ends[e])
				local n = nodeAt(x, my * y, z + incline * x)
				n.edges[#n.edges + 1] = record
				local k = reach[e]
				record[e] = { node = n, dir = { k * cos(h), k * my * sin(h), k * (grade + incline * cos(h)) } }
				if record.fit then
					record.fit[e] = { x, y, (b - a) * k * cos(h), (b - a) * k * sin(h) }
				end
			end
			records[#records + 1] = record
		end
	end

	-- An edge too short to build, as where a crossing falls right beside the end of a curve, is joined with the
	-- edge that continues it, if nothing else meets the two at the node between them.
	local function replace(list, old, new)
		for i = 1, #list do
			if list[i] == old then
				list[i] = new
			end
		end
	end
	-- the pieces of an edge as part of a longer one, in which it starts at the distance offset
	local function addPieces(pieces, record, forward, offset)
		for k = 1, #record.pieces do
			local p = record.pieces[k]
			pieces[#pieces + 1] = {
				path = p.path, a = p.a, b = p.b,
				start = offset + (forward and p.start or record.length - p.start - (p.b - p.a)),
				along = p.along == forward,
			}
		end
	end
	local i = 1
	while i <= #records do
		local short = records[i]
		if not short.dead and short.length < MIN_EDGE_LENGTH then
			for e = 1, 2 do
				local middle = short[e].node
				local other = middle.edges[1] == short and middle.edges[2] or middle.edges[1]
				if #middle.edges == 2 and other ~= short and other[1].node ~= other[2].node then
					local far = other[1].node == middle and 2 or 1
					local from, to = short[3 - e], other[far]
					local fromSign, toSign = e == 2 and 1 or -1, far == 2 and 1 or -1
					local joined = {
						kind = other.kind,
						length = short.length + other.length,
						pieces = { },
						{ node = from.node, dir = { fromSign * from.dir[1], fromSign * from.dir[2], fromSign * from.dir[3] } },
						{ node = to.node, dir = { toSign * to.dir[1], toSign * to.dir[2], toSign * to.dir[3] } },
					}
					addPieces(joined.pieces, short, e == 2, 0)
					addPieces(joined.pieces, other, far == 2, short.length)
					replace(from.node.edges, short, joined)
					replace(to.node.edges, other, joined)
					middle.edges = { }
					short.dead = true
					other.dead = true
					records[#records + 1] = joined
					break
				end
			end
		end
		i = i + 1
	end

	if probing then
		-- only the open ends of the layout are wanted: for each the path that ends there, and which of its ends it is
		local open = { }
		for m = 1, #records do
			local record = records[m]
			for e = 1, (not record.dead) and 2 or 0 do
				if #record[e].node.edges == 1 then
					local last = record.pieces[1]
					for q = 2, #record.pieces do
						local piece = record.pieces[q]
						if (e == 1) == (piece.start < last.start) then
							last = piece
						end
					end
					open[#open + 1] = { path = last.path, atStart = (e == 1) == last.along }
				end
			end
		end
		return open
	end

	-- Signals. An edge carries one at most; a signal stands at a distance from the edge's first node and is for
	-- trains that run the way the edge does (forward) or against it.
	local function setSignal(record, distance, forward, oneWay, param)
		record.signals = record.signals or { }
		record.signals[#record.signals + 1] = { distance = min(max(distance, 0), record.length), forward = forward,
			oneWay = oneWay, param = param }
	end
	-- How far along the curve of a fitted edge (from 0 to 1) the point lies that is nearest to (x, y).
	-- (and at least a good meter from its ends)
	local function alongFit(fit, x, y, length)
		local best, at = math.huge, 0.5
		local margin = min(49, max(2, ceil(120 / length)))
		for n = margin, 100 - margin do
			local u = n / 100
			local c00, c10 = 2 * u ^ 3 - 3 * u ^ 2 + 1, u ^ 3 - 2 * u ^ 2 + u
			local c01, c11 = -2 * u ^ 3 + 3 * u ^ 2, u ^ 3 - u ^ 2
			local dx = c00 * fit[1][1] + c10 * fit[1][3] + c01 * fit[2][1] + c11 * fit[2][3] - x
			local dy = c00 * fit[1][2] + c10 * fit[1][4] + c01 * fit[2][2] + c11 * fit[2][4] - y
			if dx * dx + dy * dy < best then
				best, at = dx * dx + dy * dy, u
			end
		end
		return at
	end
	if opts.signals then
		-- those the layout asks for at a place of a path
		for i = 1, #paths do
			local path = paths[i]
			for k = 1, #path.signals do
				local signal = path.signals[k]
				local placed = false
				for m = 1, #records do
					local record = records[m]
					for q = 1, (not record.dead and not placed) and #record.pieces or 0 do
						local piece = record.pieces[q]
						if piece.path == path and signal.s >= piece.a and signal.s <= piece.b then
							local distance = piece.start + (piece.along and signal.s - piece.a or piece.b - signal.s)
							local param = nil
							if record.fit and #record.pieces == 1 then
								local sx, sy = path:pose(signal.s)
								param = alongFit(record.fit, sx, sy, record.length)
							end
							setSignal(record, distance, piece.along == signal.forward, signal.oneWay, param)
							placed = true
							break
						end
					end
				end
			end
		end
	end

	local edges = { NORMAL = { }, BRIDGE = { }, TUNNEL = { } }
	local nodes = { NORMAL = { }, BRIDGE = { }, TUNNEL = { } }
	for k = 1, #records do
		local record = records[k]
		if not record.dead then
			local list = edges[record.kind]
			record.index = floor(#list / 2)
			for e = 1, 2 do
				local n, dir = record[e].node, record[e].dir
				list[#list + 1] = {
					{ n[1], n[2], n[3] },
					{ record.length * dir[1], record.length * dir[2], record.length * dir[3] },
				}
				nodes[record.kind][#list] = n
			end
		end
	end

	local edgeLists = { }
	local kinds = { "NORMAL", "BRIDGE", "TUNNEL" }
	-- number of the first edge of each kind: the game counts the edges through all lists
	local firstEdge = { }
	local count = 0
	for i = 1, #kinds do
		firstEdge[kinds[i]] = count
		count = count + floor(#edges[kinds[i]] / 2)
	end
	for i = 1, #kinds do
		local kind = kinds[i]
		if #edges[kind] > 0 then
			local list = {
				type = "TRACK",
				params = { type = opts.template },
				edges = edges[kind],
				snapNodes = { },
				freeNodes = { },
			}
			if kind == "BRIDGE" then
				list.edgeType = "BRIDGE"
				list.edgeTypeName = opts.bridge
			elseif kind == "TUNNEL" then
				list.edgeType = "TUNNEL"
				list.edgeTypeName = opts.tunnel
			end
			for k = 1, #edges[kind] do
				-- (every node is free: the tracks are the player's own once built, and stay when the mod is removed)
				list.freeNodes[k] = k - 1
				-- open track ends may connect to tracks that are already there
				if #nodes[kind][k].edges == 1 then
					list.snapNodes[#list.snapNodes + 1] = k - 1
				end
			end
			edgeLists[#edgeLists + 1] = list
		end
	end

	local result = {
		models = { },
		edgeLists = edgeLists,
		groundFaces = { },
		cost = 0,
	}
	-- The signals are not part of what the construction hands to the game. As `edgeObjects` of the result they
	-- went by the number of the edge, and the game joins and cuts the edges of free track; and a construction
	-- cannot make a signal one-way. The game script (slips.script.tl) puts them on the built track instead, by
	-- where they stand: it runs the layout again and reads this list. `lastEdgeObjects` is the same in the form of
	-- the result's edge objects, for the checks of track_patterns_tool.py.
	lib.lastSignals, lib.lastEdgeObjects = { }, { }
	if opts.signals then
		for k = 1, #records do
			local record = records[k]
			for q = 1, (not record.dead and record.signals) and #record.signals or 0 do
				local signal = record.signals[q]
				local a, b = record[1], record[2]
				local p0, p1 = { a.node[1], a.node[2], a.node[3] }, { b.node[1], b.node[2], b.node[3] }
				local t0, t1 = { }, { }
				for c = 1, 3 do
					t0[c], t1[c] = record.length * a.dir[c], record.length * b.dir[c]
				end
				-- (as far along the edge's curve from its nearer end as the path has the signal from there: on an edge
				-- that is a curve and a straight in one, a share of its length is not the same share of its curve,
				-- and where pieces are joined the edge does not follow the path exactly)
				local fromStart = signal.distance <= record.length / 2
				local want = fromStart and signal.distance or record.length - signal.distance
				local t = signal.param or lib.alongCurve(p0, t0, p1, t1, fromStart, want)
				lib.lastEdgeObjects[#lib.lastEdgeObjects + 1] = {
					edge = firstEdge[record.kind] + record.index,
					param = t,
					left = signal.forward ~= lib.SIGNAL_RIGHT_OF_TRAIN,
					model = opts.signals.model,
					oneWay = signal.oneWay and true or false,
				}
				local entry = {
					oneWay = signal.oneWay and true or false,
					rightOfTrain = lib.SIGNAL_RIGHT_OF_TRAIN,
					model = opts.signals.model,
					-- (to place it again on the edge as a layout changes it afterwards: lib.placeSignals)
					ends = { p0, p1 }, fromStart = fromStart, want = want, forward = signal.forward,
				}
				entry.position, entry.heading = lib.poseOnCurve(p0, t0, p1, t1, t, signal.forward)
				lib.lastSignals[#lib.lastSignals + 1] = entry
			end
		end
	end
	return result
end

-- The point of the cubic curve from p0 to p1 (tangents t0, t1) that lies `want` meters along it from its start (or
-- from its end), as its parameter from 0 to 1.
function lib.alongCurve(p0, t0, p1, t1, fromStart, want)
	local function at(u)
		local h00, h10 = 2 * u ^ 3 - 3 * u ^ 2 + 1, u ^ 3 - 2 * u ^ 2 + u
		local h01, h11 = -2 * u ^ 3 + 3 * u ^ 2, u ^ 3 - u ^ 2
		return h00 * p0[1] + h10 * t0[1] + h01 * p1[1] + h11 * t1[1], h00 * p0[2] + h10 * t0[2] + h01 * p1[2] + h11 * t1[2],
			h00 * p0[3] + h10 * t0[3] + h01 * p1[3] + h11 * t1[3]
	end
	local run, lx, ly, lz = 0, at(fromStart and 0 or 1)
	for n = 1, 2000 do
		local u = fromStart and n / 2000 or 1 - n / 2000
		local x, y, z = at(u)
		run = run + sqrt((x - lx) ^ 2 + (y - ly) ^ 2 + (z - lz) ^ 2)
		lx, ly, lz = x, y, z
		if run >= want then
			return u
		end
	end
	return fromStart and 1 or 0
end

-- The point of that curve at the parameter u, and its heading for trains that run along it (forward) or against it.
function lib.poseOnCurve(p0, t0, p1, t1, u, forward)
	local h00, h10 = 2 * u ^ 3 - 3 * u ^ 2 + 1, u ^ 3 - 2 * u ^ 2 + u
	local h01, h11 = -2 * u ^ 3 + 3 * u ^ 2, u ^ 3 - u ^ 2
	local d00, d10 = 6 * u * u - 6 * u, 3 * u * u - 4 * u + 1
	local d01, d11 = -6 * u * u + 6 * u, 3 * u * u - 2 * u
	local position, heading = { }, { }
	for c = 1, 3 do
		position[c] = h00 * p0[c] + h10 * t0[c] + h01 * p1[c] + h11 * t1[c]
		heading[c] = (d00 * p0[c] + d10 * t0[c] + d01 * p1[c] + d11 * t1[c]) * (forward and 1 or -1)
	end
	return position, heading
end

-- Places lib.lastSignals again on the edges of `result` as they are now (a layout may fit some edges anew after
-- lib.build): each on the edge between the same two nodes, as far from the same end along it.
function lib.placeSignals(result)
	local function same(p, q)
		return abs(p[1] - q[1]) < 1e-3 and abs(p[2] - q[2]) < 1e-3 and abs(p[3] - q[3]) < 1e-3
	end
	for _, signal in ipairs(lib.lastSignals) do
		local a, b = signal.ends[1], signal.ends[2]
		for _, list in ipairs(result.edgeLists) do
			local edges = list.edges
			for i = 1, #edges - 1, 2 do
				local p0, t0, p1, t1 = edges[i][1], edges[i][2], edges[i + 1][1], edges[i + 1][2]
				local along = same(p0, a) and same(p1, b)
				if along or (same(p0, b) and same(p1, a)) then
					local fromStart = signal.fromStart == along
					local u = lib.alongCurve(p0, t0, p1, t1, fromStart, signal.want)
					signal.position, signal.heading = lib.poseOnCurve(p0, t0, p1, t1, u, signal.forward == along)
				end
			end
		end
	end
end

-- Whether another track stands where the post of a signal at the station s of a path would: beside the track, on
-- the side of the train the signal is for that signals stand on.
local function postBlocked(paths, path, s, forward, mirror, clear)
	local side = (lib.SIGNAL_RIGHT_OF_TRAIN and 1 or -1) * (mirror and -1 or 1) * (forward and 1 or -1)
	local x, y, h = path:pose(s)
	local z = path:height(s)
	local px, py = x + side * lib.SIGNAL_POST * sin(h), y - side * lib.SIGNAL_POST * cos(h)
	for k = 1, #paths do
		local other = paths[k]
		if other ~= path then
			local dist, station = distanceTo(other, px, py)
			if dist < (clear or lib.SIGNAL_POST_CLEAR) and abs(other:height(station) - z) < 3 then
				return true
			end
		end
	end
	return false
end

-- How far behind an open end of a path a train entering there has to stop for the first switch or crossing: the
-- distance along the path to the place where the track that meets it there comes closer than lib.SIGNAL_CLEAR.
-- Nil if the path meets no other track. (Tracks that only run close beside it do not count: a train waiting
-- next to the other track of its own line is in nobody's way.)
local function firstConflict(paths, path, atStart, mirror)
	-- the tracks that meet the path at one of its stations
	local beside = { }
	local function meeting(s)
		local x, y = path:pose(s)
		local z = path:height(s)
		local found = { }
		for k = 1, #paths do
			local other = paths[k]
			if other ~= path then
				local dist, station = distanceTo(other, x, y)
				if dist < 0.5 and abs(other:height(station) - z) < 1 then
					-- A track that only leaves here is no conflict: where a track with one direction splits,
					-- no train can come the other way out of the track that branches off. (Seen
					-- on the flying junction: a signal there guards nothing.)
					local oneWay = path.way == "forward" or path.way == "backward"
					local leaves = (station < 0.5 and other.way == "forward")
						or (station > other.len - 0.5 and other.way == "backward")
					if not (oneWay and leaves) then
						found[#found + 1] = other
					else
						-- (a train waiting further on still has to stand clear of it)
						beside[#beside + 1] = other
					end
				end
			end
		end
		return found
	end
	-- Other tracks meet a path at its marks, and at its far end if that is no open end. The first of these
	-- places, counted from the open end:
	local first, partners
	local function candidate(s)
		local u = atStart and s or path.len - s
		if u > 0.5 and (not first or u < first) then
			local found = meeting(s)
			if #found > 0 then
				first, partners = u, found
			end
		end
	end
	for i = 1, #path.marks do
		candidate(path.marks[i])
	end
	candidate(atStart and path.len or 0)
	if not first then
		return nil
	end
	-- Back towards the open end for as long as one of those tracks is still too close, or any track stands where
	-- the signal's post would: beside the track on the side of the arriving train that signals stand on. (A post
	-- on another track's ground makes the layout impossible to build, and crashed the game once.)
	local u = first
	while u > 0 do
		local s = atStart and u - 1 or path.len - (u - 1)
		local x, y = path:pose(s)
		local close = postBlocked(paths, path, s, atStart, mirror)
		for k = 1, #partners do
			if distanceTo(partners[k], x, y) < lib.SIGNAL_CLEAR then
				close = true
			end
		end
		for k = 1, #beside do
			if distanceTo(beside[k], x, y) < lib.SIGNAL_CLEAR then
				close = true
			end
		end
		-- (the signal itself stands lib.SIGNAL_INSET before this place: it has to be clear there too of a track
		-- that split off on the way)
		local behind = u - 1 - lib.SIGNAL_INSET
		if #beside > 0 and behind > 0 then
			local sb = atStart and behind or path.len - behind
			local bx, by = path:pose(sb)
			if postBlocked(paths, path, sb, atStart, mirror) then
				close = true
			end
			for k = 1, #beside do
				if distanceTo(beside[k], bx, by) < lib.SIGNAL_CLEAR then
					close = true
				end
			end
		end
		if not close then
			break
		end
		u = u - 1
	end
	return max(u, 0)
end

-- Writes the paths out as the result of a construction (see build above for opts).
--
-- With opts.signals, entry signals are added at the open ends of the layout. Each path says which way trains run
-- on it (path.way: "forward" along the path, "backward", or "both", which it also is if nothing is said). Where
-- trains enter the layout on a track with one direction, a one-way signal stops them; where they leave on it there
-- is none; a track used both ways gets a two-way signal. The signal stands as close to the first switch or
-- crossing as it can without a waiting train being in the way of the other track: the later a train has to ask
-- for its way through, the shorter it keeps the others out. A path can keep its ends free of entry signals
-- (path.quietStart, path.quietEnd).
function lib.build(paths, opts)
	if not opts.signals then
		return build(paths, opts)
	end
	-- the signals the layout asks for move to where their posts have room, if they may
	for i = 1, #paths do
		local path = paths[i]
		for k = 1, #path.signals do
			local signal = path.signals[k]
			local moved = 0
			while signal.slide and moved < 80 and signal.s + signal.slide > 1 and signal.s + signal.slide < path.len - 1
					and postBlocked(paths, path, signal.s, signal.forward, opts.mirror, signal.postClear) do
				signal.s = signal.s + signal.slide
				moved = moved + 1
			end
		end
	end
	-- which ends are open is only known once the tracks are put together: a first pass for that
	local open = build(paths, opts, true)
	for i = 1, #open do
		local path, atStart = open[i].path, open[i].atStart
		local way = path.way or "both"
		local quiet = (atStart and path.quietStart) or (not atStart and path.quietEnd)
		local entering = way == "both" or (way == "forward") == atStart
		if not quiet and entering then
			local first = firstConflict(paths, path, atStart, opts.mirror)
			-- (where the track ends before it is clear of the others, the signal stands right at its end)
			local distance = min(lib.SIGNAL_END, path.len / 2)
			-- (path.signalsAtEnds: the layout wants them at the ends of its tracks, not before the first switch)
			if first and not path.signalsAtEnds then
				distance = min(max(distance, first - lib.SIGNAL_INSET), max(path.len - lib.SIGNAL_END, path.len / 2))
			end
			path:signal(atStart and distance or path.len - distance, atStart, way ~= "both")
			path.signals[#path.signals].away = atStart and -1 or 1
		end
	end
	return build(paths, opts)
end

return lib
