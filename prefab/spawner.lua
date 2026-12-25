#version 2
-- The spawn menu's marker (prefab/spawner*.xml). Dreadweaver itself, spider.lua (dwSpawnMenu), finds the placed marker, tags it
-- "account", counts 7 s down over it and brings the spider out. But the game's spawn menu lists the marker of every
-- SUBSCRIBED mod, enabled or not (data/script/spawn.lua: mods.available): with the mod not enabled nothing runs, and
-- the marker just lay there. This little script comes with the marker, so it runs either way: nobody took the marker
-- on for WAIT s after it was put down -> it says why, over it.

local WAIT = 1.5
local cube, t0 = 0, nil

function server.init()
	cube = FindBody("dreadweaverspawn")
	shared.hint = false
end

local function placed()                                           -- (the menu's preview has mask 0 on every shape)
	for _, sh in ipairs(GetBodyShapes(cube) or {}) do
		local _, mask = GetShapeCollisionFilter(sh)
		if (mask or 0) ~= 0 then return true end
	end
	return false
end

function server.tick(dt)
	local want = false
	if cube ~= 0 and IsHandleValid(cube) and not HasTag(cube, "account") then
		if not t0 and placed() then t0 = GetTime() end
		want = t0 ~= nil and GetTime() - t0 > WAIT
	end
	if want ~= shared.hint then
		shared.hint = want
		if want then SetTag(cube, "achint") end
	end
end

function client.init()
	cube = FindBody("dreadweaverspawn")
end

function client.draw()
	if not shared.hint or cube == 0 or not IsHandleValid(cube) then return end
	local p = GetBodyTransform(cube).pos
	if VecLength(VecSub(p, GetCameraTransform().pos)) > 25 then return end
	local x, y, d = UiWorldToPixel(VecAdd(p, Vec(0, 0.6, 0)))
	if not d or d <= 0 then return end
	UiPush()
	UiTranslate(x, y)
	UiAlign("center bottom")
	UiColor(0, 0, 0, 0.75)
	UiImageBox("ui/common/box-solid-6.png", 560, 112, 6, 6)
	UiTranslate(0, -72)
	UiFont("bold.ttf", 28)
	UiColor(1, 0.85, 0.5, 1)
	UiText("Dreadweaver is not enabled")
	UiTranslate(0, 28)
	UiFont("regular.ttf", 22)
	UiColor(1, 1, 1, 1)
	UiText("Turn it on in the main menu: Mod manager > Global mods")
	UiTranslate(0, 27)
	UiText("(in multiplayer: the host), then start the map again.")
	UiPop()
end
