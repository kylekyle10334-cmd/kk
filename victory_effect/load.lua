-- Downloads the victory effect (2021 / 2023 Champions) into the executor workspace and runs it.
local BASE = "https://raw.githubusercontent.com/kylekyle10334-cmd/kk/main/victory_effect/"
local FILES = {
	{"champions_burst.ogg", 43979},
	{"champions_center.ogg", 295741},
	{"champions_intro.ogg", 497445},
	{"floor.png", 182160},
	{"glow.png", 11117},
	{"mark.png", 8292},
	{"sky_eclipse_Bk.png", 64272},
	{"sky_eclipse_Dn.png", 19136},
	{"sky_eclipse_Ft.png", 16168},
	{"sky_eclipse_Lf.png", 57058},
	{"sky_eclipse_Rt.png", 48138},
	{"sky_eclipse_Up.png", 76308},
	{"sky_gold_Bk.png", 212585},
	{"sky_gold_Dn.png", 287518},
	{"sky_gold_Ft.png", 160114},
	{"sky_gold_Lf.png", 212096},
	{"sky_gold_Rt.png", 191868},
	{"sky_gold_Up.png", 83913},
	{"victory.ogg", 377271},
	{"victory_eclipse.ogg", 703097},
	{"vignette.png", 33197},
}
if not isfolder("victory_effect") then makefolder("victory_effect") end
if not isfolder("victory_effect/assets") then makefolder("victory_effect/assets") end
for _, f in FILES do
	local path = "victory_effect/assets/" .. f[1]
	if not isfile(path) or #readfile(path) ~= f[2] then
		local data = game:HttpGet(BASE .. "assets/" .. f[1])
		assert(#data == f[2], "victory effect: incomplete download " .. f[1])
		writefile(path, data)
	end
end
local source = game:HttpGet(BASE .. "victory_effect.lua")
writefile("victory_effect/victory_effect.lua", source)
return assert(loadstring(source, "victory_effect"))()
