"""Runs the script's own event and command code in luau.exe against made-up duel packets.

usage: python -I test_triggers.py <victory_effect.lua> <luau.exe> <work dir>
"""
import os
import subprocess
import sys

script, luau, work = sys.argv[1:4]
source = open(script, encoding="utf-8").read()


def section(first, last):
    a = source.index(first)
    return source[a:source.index(last)]


events = section("local connections = {}", "local function track()")
messages = section("local TEXT = {", "------------------------------------------------------------------------------------------------- events")
commands = section("local WORDS = {", 'local chatCommand = Instance.new("TextChatCommand")')

prelude = r'''
local now = 100
local os = { clock = function() return now end }
local task = { defer = function(f) f() end, delay = function(_, f) f() end }
local started, stopped, said = {}, 0, {}
local config = { mode = 23, trigger = "win", giant = true, enabled = true, lang = "en", volume = 1 }
local scene = nil
local function start(target) started[#started + 1] = target.name; scene = {} return true end
local function stop() stopped += 1; scene = nil end
local function saveConfig() end
local function preview(mode) said[#said + 1] = "preview " .. mode return true end
local lastError
local LocalizationService = { RobloxLocaleId = "zh-tw" }
local TextChatService = { FindFirstChild = function()
	return { FindFirstChild = function() return { DisplaySystemMessage = function(_, t) said[#said + 1] = t end } end }
end }
local V3 = function(x, y, z) return { X = x, Y = y, Z = z } end
local vec = {}
vec.__add = function(a, b) return setmetatable({ X = a.X + b.X, Y = a.Y + b.Y, Z = a.Z + b.Z }, vec) end
vec.__sub = function(a, b) return setmetatable({ X = a.X - b.X, Y = a.Y - b.Y, Z = a.Z - b.Z }, vec) end
V3 = function(x, y, z) return setmetatable({ X = x, Y = y, Z = z }, vec) end
local function rootOf() return nil end
local function groundBelow() return nil end
local function snapshot() return {} end

local names = { a = "DuelerChanged", b = "EliminationFeed", c = "DataValueChanged", d = "Status", e = "RoundFinish", f = "FinalResults" }
local ReplicatedStorage = { Modules = { EnumLibrary = "lib" } }
local require = function(x)
	if x == "lib" then
		return { FromEnum = function(_, v) return names[v] end }
	end
	return x
end

local me = { UserId = 1, DisplayName = "me" }
local mate = { UserId = 2, DisplayName = "mate" }
local foe = { UserId = 3, DisplayName = "foe" }
local foe2 = { UserId = 4, DisplayName = "foe2" }
local data = { TeamID = "1", DuelerID = "0" }
local mine = { Get = function(_, k) return data[k] end }
local state = { Scores = { ["1"] = 0, ["2"] = 0 }, ScoreNeededToWin = 5 }
local alive = {}
local function dueler(id, player, team)
	return { Data = { ObjectID = id }, Player = player,
		Get = function() return team end, IsAlive = function() return alive[id] ~= false end }
end
local function newDuel()
	table.clear(alive)
	return {
		Data = { ObjectID = "obj" }, LocalDueler = mine,
		Duelers = { dueler("me", me, "1"), dueler("mate", mate, "1"), dueler("foe", foe, "2"), dueler("foe2", foe2, "2") },
		Get = function(_, k) return state[k] end,
	}
end
local duel = newDuel()
local player = { PlayerScripts = { Controllers = { DuelController = nil } } }
player = setmetatable(me, { __index = player })
me.PlayerScripts = { Controllers = { DuelController = { CurrentObject = duel, inDuel = true,
	GetDuel = function(self) if self.inDuel then return self.CurrentObject end return nil end } } }
'''

tests = r'''
local failures = 0
local function check(label, ok)
	print((ok and "PASS " or "FAIL ") .. label)
	if not ok then failures += 1 end
end
local function fresh(trigger, needed)
	config.trigger, state.ScoreNeededToWin = trigger, needed
	state.Scores = { ["1"] = 0, ["2"] = 0 }
	table.clear(started)
	duel = newDuel()
	me.PlayerScripts.Controllers.DuelController.CurrentObject = duel
	for _, other in { foe, foe2, mate } do
		seen[other] = { position = V3(0, 5, 0), ground = V3(0, 0, 0), skin = {} }
	end
	finisher, wonAt, startedFor, lastKillStart = nil, nil, nil, 0
	now += 100
end
local function killed(victim, by) onReplicate("x", "obj", "a", victim, "b", by) end
local function roundWon(team) onReplicate("x", "obj", "e", team, -0.5) end
local function results(winners) onReplicate("x", "obj", "f", 123, winners, {}) end

fresh("win", 5); killed("foe", me); state.Scores["1"] = 5; roundWon("1")
check("match point won with my kill starts once", #started == 1 and started[1] == "foe")
results({ "0" })
check("final results afterwards do not start it again", #started == 1)

fresh("win", 5); killed("foe", me); state.Scores["1"] = 2; roundWon("1")
check("a round that does not end the match stays quiet", #started == 0)

fresh("win", 5); killed("foe", me); state.Scores["1"] = 5; now += 3; roundWon("1")
check("a kill older than 2.5 s is not the final kill", #started == 0)

fresh("win", 5); killed("foe", me); killed("foe", mate); state.Scores["1"] = 5; roundWon("1"); results({ "0" })
check("a teammate's later kill cancels mine", #started == 0)

fresh("win", 5); killed("foe", me); state.Scores["2"] = 5; roundWon("2"); results({ "1" })
check("a lost match stays quiet", #started == 0)

fresh("win", nil); killed("foe", me); roundWon("1"); now += 6; results({ "0" })
check("without a score target, final results start it", #started == 1)

fresh("kill", 5); killed("foe", me)
check("kill mode starts on my elimination", #started == 1)
now += .4; killed("foe", me)
check("kill mode is throttled for a second", #started == 1)
now += 1; killed("foe", me)
check("kill mode restarts later", #started == 2)
now += 2; killed("foe", mate)
check("kill mode ignores other players' kills", #started == 2)
fresh("kill", 5); killed("foe", me.UserId)
check("an eliminator sent as a UserId also counts", #started == 1)
check("eliminated message in English", said[#said] == "[Victory Effect] You eliminated foe")
config.lang = "auto"; fresh("kill", 5); killed("foe", me)
check("eliminated message in Traditional Chinese on a zh locale", said[#said] == "[Victory Effect] 你擊殺了 foe")
config.lang = "en"

fresh("kill", 5); onReplicate("x", "someoneElse", "a", "foe", "b", me)
check("another duel's packets are ignored", #started == 0)
fresh("kill", 5); duel.LocalDueler = nil; killed("foe", me)
check("a watched duel is ignored", #started == 0)
local before = stopped
onReplicate("x", "obj", "c", "d", "RoundStarting")
check("a watched duel cannot stop the effect", stopped == before)
fresh("kill", 5); onReplicate("x", "obj", "c", "d", "RoundStarting")
check("my new round stops the effect", stopped == before + 1)
fresh("kill", 5); config.enabled = false; killed("foe", me); config.enabled = true
check("disabled means nothing starts", #started == 0)

fresh("death", 5); killed("foe", mate)
check("death mode starts when a teammate eliminates an enemy", #started == 1 and started[1] == "foe")
now += 2; killed("foe", nil)
check("death mode also counts a death without a killer", #started == 2)
now += 2; killed("mate", foe)
check("death mode ignores a teammate dying", #started == 2)
now += 2; killed("me", foe)
check("death mode ignores my own death", #started == 2)
fresh("death", 5); config.enabled = false; killed("foe", me); config.enabled = true
check("death mode respects the off switch", #started == 0)

fresh("wipe", 5); killed("foe", me)
check("wipe mode waits while an enemy is alive", #started == 0)
alive.foe = false; now += 5; killed("foe2", mate)
check("wipe mode starts when the last enemy goes down", #started == 1 and started[1] == "foe2")
check("wipe message", said[#said] == "[Victory Effect] Enemy team wiped: foe2")
fresh("wipe", 5); killed("foe", me); now += .3; killed("foe2", me)
check("two enemies at once count as a wipe before they show as dead", #started == 1)
fresh("wipe", 5); killed("foe", me); now += 3; killed("foe2", me)
check("an enemy that respawned keeps the team alive", #started == 0)
fresh("wipe", 5); alive.mate = false; killed("mate", foe); killed("me", foe)
check("my own team being wiped stays quiet", #started == 0)

local controller = me.PlayerScripts.Controllers.DuelController
for _, mode in { "kill", "death" } do
	fresh(mode, 5); killed("foe", me); local n = stopped; roundWon("2")
	check(mode .. " effect closes when the round ends", stopped == n + 1 and scene == nil)
end
fresh("wipe", 5); alive.foe = false; killed("foe2", me); local n = stopped; roundWon("1")
check("wipe effect stays through the round end", stopped == n and scene ~= nil)
onReplicate("x", "obj", "c", "d", "RoundStarting")
check("wipe effect closes at the next round", scene == nil)
fresh("win", 5); killed("foe", me); state.Scores["1"] = 5; roundWon("1")
leftDuel()
check("the winning effect stays while still in the duel", scene ~= nil)
controller.inDuel = false; leftDuel(); controller.inDuel = true
check("leaving the duel closes it", scene == nil)
scene = {}; controller.inDuel = false; leftDuel(); roundWon("1"); controller.inDuel = true
check("a preview is not closed by these", scene ~= nil)

command("/victory 有人死"); check("/victory 有人死", config.trigger == "death")
command("/victory wipe"); check("/victory wipe", config.trigger == "wipe")
command("/victory 21"); check("/victory 21", config.mode == 21)
command("/victory 2023"); check("/victory 2023", config.mode == 23)
command("/victory 擊殺"); check("/victory 擊殺", config.trigger == "kill")
command("/victory 勝利"); check("/victory 勝利", config.trigger == "win")
command("/victory 預覽 21"); check("/victory 預覽 21", said[#said] == "preview 21")
command("/vfx preview"); check("/vfx preview uses the current mode", said[#said] == "preview 23")
command("/victory 巨人 關"); check("/victory 巨人 關", config.giant == false)
command("/victory volume 40"); check("/victory volume 40", config.volume == .4)
command("/victory 關"); check("/victory 關", config.enabled == false)
command("/victory on"); check("/victory on", config.enabled == true)
command("/victory lang zh"); check("/victory lang zh", config.lang == "zh" and said[#said]:find("預覽") ~= nil)
command("/victory nonsense"); check("unknown words print help", said[#said]:find("/victory") ~= nil)
print(failures == 0 and "ALL PASS" or (failures .. " FAILED"))
'''

path = os.path.join(work, "trigger_test.lua")
open(path, "w", encoding="utf-8", newline="\n").write(prelude + messages + events + commands + tests)
sys.exit(subprocess.run([luau, "trigger_test.lua"], cwd=work).returncode)
