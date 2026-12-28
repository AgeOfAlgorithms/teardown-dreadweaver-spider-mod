-- lhlink.lua: LHLink, the Living Humans mod's people as prey (server; Noobmaster69's mod, Workshop 3823255433). They are
-- read from the registry keys that mod publishes (level.livinghumans.<n>.*, level.eco.*): nothing of it is included, and
-- nothing happens when it isn't running. A person's id here is "lh_<n>", beside the Villagers mod's ids.
-- The same file in Clickers, Dreadweaver, Lily and Abyssipede (tools/joint_test.py checks that the copies match).
-- Included by main.lua (no #version line). One global: LHLink.

LHLink = {}

local REG, ECO = "level.livinghumans", "level.eco"
local MAUL = 1.8                     -- their bites add up: this much kills (a player's whole health)
local SCAN = 0.1
local list, known, scanT = {}, {}, -100
local mine = {}                      -- the monsters published: uid -> true
local pubT = -100
local shotSeen, swingSeen
local loud = {}                      -- hid -> until when they are as loud as a shot / a scream
local taken = {}                     -- hid -> what we did to them so far (0..1 of a player's health)
local held = {}                      -- hid -> {uid, bodies = {{body, offset, rot}}}
local BONES = {"pelvis", "stomach", "chest", "neck", "head", "shoulder_l", "arm_upper_l", "arm_lower_l", "hand_l",
	"shoulder_r", "arm_upper_r", "arm_lower_r", "hand_r", "leg_upper_l", "leg_lower_l", "foot_l", "toes_l",
	"leg_upper_r", "leg_lower_r", "foot_r", "toes_r"}

local function eco(hid) return ECO .. ".human_" .. hid end
local function vec(b, x, y, z) return Vec(GetFloat(b .. (x or ".x")), GetFloat(b .. (y or ".y")), GetFloat(b .. (z or ".z"))) end

function LHLink.is(id) return type(id) == "string" and string.sub(id, 1, 3) == "lh_" end
function LHLink.hid(id) return string.sub(id, 4) end

-- their own shots make them loud (the ring is read here for everyone; LHLink.shots reads it again for its hits)
local shotNoise
local function listen(t)
	local seq = GetInt("level.lhshot.seq")
	for n = math.max((shotNoise or seq) + 1, seq - 63), seq do
		local by = GetString("level.lhshot." .. (n % 64) .. ".by")
		if string.sub(by, 1, 1) == "h" then loud[string.sub(by, 2)] = t + 0.6 end
	end
	shotNoise = seq
end

local function scan()
	local t = GetTime()
	if t - scanT < SCAN and t >= scanT then return end
	scanT = t
	local out, now = {}, {}
	local ids = ListKeys(REG) or {}
	if #ids > 0 then
		listen(t)
		for _, hid in ipairs(ids) do
			local b = REG .. "." .. hid
			local anim = tonumber(hid)
			if anim and HasKey(b .. ".x") and HasKey(b .. ".status") and GetString(b .. ".status") ~= "dead" and IsHandleValid(anim) then
				local chest = vec(b)
				QueryRequire("physical static")
				local hit, d = QueryRaycast(chest, Vec(0, -1, 0), 1.6)
				local feet = Vec(chest[1], chest[2] - (hit and d or 1.1), chest[3])
				local old = known[hid]
				local vel, face = Vec(0, 0, 0), old and old.face or Vec(0, 0, -1)
				if old and t > old.t then
					vel = VecLerp(old.vel, VecScale(VecSub(chest, old.chest), 1 / (t - old.t)), 0.5)
					if VecLength(vel) > 14 then vel = Vec(0, 0, 0) end   -- (moved there, not run)
				end
				local sp = math.sqrt(vel[1] * vel[1] + vel[3] * vel[3])
				if sp > 0.4 then face = Vec(vel[1] / sp, 0, vel[3] / sp) end
				local scream = GetFloat(b .. ".scream")
				if old and scream ~= old.scream then loud[hid] = t + 1.2 end
				local noise = (loud[hid] or -1) > t and 1 or (sp > 4 and 0.7 or (sp > 1.2 and 0.3 or 0.02))
				local by = GetString(eco(hid) .. ".heldBy")
				local e = {id = "lh_" .. hid, hid = hid, t = t, chest = chest, feet = feet, vel = vel, face = face, speed = sp, noise = noise,
					scream = scream, carried = by ~= "", heldBy = by}
				out[#out + 1] = e
				now[hid] = e
			end
		end
	end
	list, known = out, now
end

-- the living ones: {id, chest, feet, vel, face, speed, noise (0..1, as a villager's), carried}
function LHLink.list() scan(); return list end
function LHLink.get(id) scan(); return known[LHLink.hid(id)] end

-- a bite or blow of `frac` of a player's health, from the monster uid (LHLink.publish) at `from`: true when it kills
function LHLink.hurt(id, frac, from, uid)
	local hid = LHLink.hid(id)
	local k, p = eco(hid), LHLink.get(id)
	if frac <= 0 or not p or not HasKey(k .. ".kind") then return p == nil end
	local d = VecSub(p.chest, from)
	d = VecLength(d) > 0.05 and VecNormalize(d) or Vec(0, -1, 0)
	local at = VecSub(p.chest, VecScale(d, 0.15))
	local n = GetInt(k .. ".hitN") + 1
	local b = k .. ".hits." .. (n % 8)
	SetFloat(b .. ".dmg", frac >= 1 and 2 or math.min(2, frac * MAUL))
	SetString(b .. ".kind", "bite")
	SetFloat(b .. ".x", at[1]); SetFloat(b .. ".y", at[2]); SetFloat(b .. ".z", at[3])
	SetFloat(b .. ".dx", d[1]); SetFloat(b .. ".dy", d[2]); SetFloat(b .. ".dz", d[3])
	SetString(b .. ".by", uid)
	SetInt(k .. ".hitN", n)
	taken[hid] = (taken[hid] or 0) + frac
	return taken[hid] >= 1
end

-- held by the monster uid with their chest at p (every tick, after physics if it can be): they go limp and scream
function LHLink.hold(id, uid, p, vel)
	local hid = LHLink.hid(id)
	local h = held[hid]
	if not h then
		local anim, c = tonumber(hid), LHLink.get(id)
		if not c or not IsHandleValid(anim) then return end
		h = {uid = uid, bodies = {}}
		local seen = {}
		local cb = GetBoneBody(anim, "chest")
		local mid = cb and cb ~= 0 and GetBodyTransform(cb).pos or c.chest
		for _, n in ipairs(BONES) do
			local b = GetBoneBody(anim, n)
			if b and b ~= 0 and IsHandleValid(b) and not seen[b] then
				seen[b] = true
				local tr = GetBodyTransform(b)
				h.bodies[#h.bodies + 1] = {b = b, off = VecSub(tr.pos, mid), rot = tr.rot}
			end
		end
		held[hid] = h
		SetString(eco(hid) .. ".heldBy", uid)
	end
	for _, e in ipairs(h.bodies) do
		if IsHandleValid(e.b) then
			SetBodyTransform(e.b, Transform(VecAdd(p, e.off), e.rot))
			SetBodyVelocity(e.b, vel or Vec(0, 0, 0))
			SetBodyAngularVelocity(e.b, Vec(0, 0, 0))
		end
	end
end

function LHLink.drop(id)
	local hid = LHLink.hid(id)
	local h = held[hid]
	held[hid] = nil
	local k = eco(hid) .. ".heldBy"
	if h and GetString(k) == h.uid then SetString(k, "") end
end

-- the monsters there are: {{uid, pos, size (m), body, status, threat (0.3: noticed, 0.9: smelt round a corner), hidden}}.
-- Their people see them, scream, run, or shoot and strike back. Ten times a second; an entry left out is gone
function LHLink.publish(kind, things)
	local t = GetTime()
	if t - pubT < 0.1 and t >= pubT then return end
	pubT = t
	local now = {}
	if #LHLink.list() > 0 then
		for _, m in ipairs(things) do
			local k = ECO .. "." .. m.uid
			now[m.uid] = true
			SetString(k .. ".kind", kind); SetString(k .. ".faction", kind)
			SetBool(k .. ".prey", false); SetBool(k .. ".alive", true)
			SetFloat(k .. ".x", m.pos[1]); SetFloat(k .. ".y", m.pos[2]); SetFloat(k .. ".z", m.pos[3])
			SetFloat(k .. ".size", m.size); SetInt(k .. ".body", m.body or 0)
			SetString(k .. ".status", m.status or ""); SetFloat(k .. ".threat", m.threat); SetBool(k .. ".hidden", m.hidden == true)
			SetInt(k .. ".beat", GetInt(k .. ".beat") + 1)
		end
	end
	for uid in pairs(mine) do if not now[uid] then ClearKey(ECO .. "." .. uid) end end
	mine = now
end

-- their blows since the last call (bullets need nothing: they are the engine's, and hit as anyone's). points(): the
-- {pos, r, ref} that can be hit, asked for only when there was one; fn(ref, point, id of who struck)
function LHLink.swings(points, fn)
	local seq = GetInt("level.lhswing.seq")
	local from = math.max((swingSeen or seq) + 1, seq - 15)
	swingSeen = seq
	if from > seq then return end
	local pts = points()
	for n = from, seq do
		local b = "level.lhswing." .. (n % 16)
		local o = VecAdd(vec(b, ".ox", ".oy", ".oz"), Vec(0, 0.9, 0))
		local f = Vec(GetFloat(b .. ".fx"), 0, GetFloat(b .. ".fz"))
		local reach = math.max(GetFloat(b .. ".r"), 1.8) + 0.5
		local best, bd = nil, 1e9
		for _, q in ipairs(pts) do
			local v = VecSub(q.pos, o)
			local d = VecLength(v)
			local fl = math.sqrt(v[1] * v[1] + v[3] * v[3])
			if d - q.r < reach and d < bd and (fl < 0.8 or (v[1] * f[1] + v[3] * f[3]) / fl > 0.25) then best, bd = q, d end
		end
		if best then fn(best.ref, best.pos, "lh_" .. string.sub(GetString(b .. ".by"), 2)) end
	end
end

-- their shots since the last call, for a target bullets pass through: fn(ref, point, id of who shot)
function LHLink.shots(points, fn)
	local seq = GetInt("level.lhshot.seq")
	local from = math.max((shotSeen or seq) + 1, seq - 63)
	shotSeen = seq
	if from > seq then return end
	local pts = points()
	for n = from, seq do
		local b = "level.lhshot." .. (n % 64)
		local o, d = vec(b, ".ox", ".oy", ".oz"), VecNormalize(vec(b, ".dx", ".dy", ".dz"))
		local range = GetFloat(b .. ".hd")                            -- (how far it flew before it hit something)
		if range <= 0 then range = math.max(GetFloat(b .. ".r"), 25) end
		local best, bd = nil, 1e9
		for _, q in ipairs(pts) do
			local v = VecSub(q.pos, o)
			local along = VecDot(v, d)
			if along > 0 and along < range + q.r + 0.5 and along < bd and VecLength(VecSub(v, VecScale(d, along))) < q.r then best, bd = q, along end
		end
		if best then fn(best.ref, best.pos, "lh_" .. string.sub(GetString(b .. ".by"), 2)) end
	end
end
