-- BallServer (Script в ServerScriptService)
-- Сервер решает всё важное: кто владеет мячом, удары, финты, отборы, кулдауны.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local PhysicsService = game:GetService("PhysicsService")

local Config = require(ReplicatedStorage:WaitForChild("BallConfig"))

---------------------------------------------------------------------
-- Remotes
---------------------------------------------------------------------
local function getOrCreate(parent, className, name)
	local obj = parent:FindFirstChild(name)
	if not obj then
		obj = Instance.new(className)
		obj.Name = name
		obj.Parent = parent
	end
	return obj
end

local remotes = getOrCreate(ReplicatedStorage, "Folder", "BallRemotes")
local actionEvent = getOrCreate(remotes, "RemoteEvent", "BallAction")
local effectEvent = getOrCreate(remotes, "RemoteEvent", "BallEffect")

---------------------------------------------------------------------
-- Группы столкновений: мяч проходит сквозь игроков (подбор по дистанции),
-- поэтому он не дёргается о ноги при дриблинге.
---------------------------------------------------------------------
local BALL_GROUP = "SoccerBall"
local CHAR_GROUP = "SoccerPlayers"
pcall(function() PhysicsService:RegisterCollisionGroup(BALL_GROUP) end)
pcall(function() PhysicsService:RegisterCollisionGroup(CHAR_GROUP) end)
PhysicsService:CollisionGroupSetCollidable(BALL_GROUP, CHAR_GROUP, false)

local function setCharGroup(part)
	if part:IsA("BasePart") then
		part.CollisionGroup = CHAR_GROUP
	end
end

---------------------------------------------------------------------
-- Мяч
---------------------------------------------------------------------
local ball = workspace:FindFirstChild(Config.BallName)
if not ball then
	ball = Instance.new("Part")
	ball.Name = Config.BallName
	ball.Shape = Enum.PartType.Ball
	ball.Size = Vector3.one * Config.BallSize
	ball.Color = Config.BallColor
	ball.Material = Enum.Material.SmoothPlastic
	ball.Position = Config.BallSpawn
	ball.Parent = workspace
end
ball.Anchored = false
ball.CanCollide = true
ball.CollisionGroup = BALL_GROUP
ball.CustomPhysicalProperties = PhysicalProperties.new(0.45, 0.45, 0.5, 1, 1)
ball:SetAttribute("OwnerUserId", 0)

local RADIUS = ball.Size.Y / 2

local ballAtt = getOrCreate(ball, "Attachment", "BallCenter")
local align = getOrCreate(ball, "AlignPosition", "DribbleAlign")
align.Attachment0 = ballAtt
align.Mode = Enum.PositionAlignmentMode.TwoAttachment
align.MaxForce = Config.DribbleMaxForce
align.Responsiveness = Config.DribbleResponsiveness
align.Enabled = false

-- След за мячом при сильных ударах
local trailA = getOrCreate(ball, "Attachment", "TrailA")
trailA.Position = Vector3.new(0, RADIUS * 0.5, 0)
local trailB = getOrCreate(ball, "Attachment", "TrailB")
trailB.Position = Vector3.new(0, -RADIUS * 0.5, 0)
local trail = getOrCreate(ball, "Trail", "ShotTrail")
trail.Attachment0 = trailA
trail.Attachment1 = trailB
trail.Lifetime = 0.25
trail.Transparency = NumberSequence.new(0.3, 1)
trail.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(120, 200, 255))
trail.Enabled = false

local kickSound
if Config.KickSoundId ~= "" then
	kickSound = getOrCreate(ball, "Sound", "KickSound")
	kickSound.SoundId = Config.KickSoundId
	kickSound.RollOffMaxDistance = 150
end

---------------------------------------------------------------------
-- Состояние
---------------------------------------------------------------------
local state = {
	owner = nil, -- Player
	dribbleAtt = nil, -- Attachment на HumanoidRootPart владельца
	feint = nil, -- { name, start, duration }
	lastKicker = nil,
	kickerBlockUntil = 0,
	priorityPlayer = nil, -- после финта-прокидки только этот игрок может подобрать
	priorityUntil = 0,
	curve = 0,
	curveUntil = 0,
}
local immuneUntil = {} -- [Player] = time
local cooldowns = {} -- [Player] = { [action] = readyTime }

local function now()
	return os.clock()
end

local function getCharParts(player)
	local char = player and player.Character
	if not char then return nil end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if not hum or not root or hum.Health <= 0 then return nil end
	return char, hum, root
end

-- Смещение от центра HumanoidRootPart до земли (отрицательное)
local function groundOffset(hum, root)
	local legs = hum.RigType == Enum.HumanoidRigType.R6 and 2 or hum.HipHeight
	return -(root.Size.Y / 2 + legs)
end

local function useCooldown(player, action, duration)
	local t = now()
	local list = cooldowns[player]
	if not list then
		list = {}
		cooldowns[player] = list
	end
	if (list[action] or 0) > t then
		return false
	end
	list[action] = t + duration
	return true
end

local function playKick()
	if kickSound then
		kickSound:Play()
	end
end

---------------------------------------------------------------------
-- Владение
---------------------------------------------------------------------
local function release()
	align.Enabled = false
	align.Attachment1 = nil
	if state.dribbleAtt then
		state.dribbleAtt:Destroy()
		state.dribbleAtt = nil
	end
	state.owner = nil
	state.feint = nil
	ball:SetAttribute("OwnerUserId", 0)
	pcall(ball.SetNetworkOwner, ball, nil)
end

local function giveTo(player)
	local _, _, root = getCharParts(player)
	if not root then return end
	release()

	local att = Instance.new("Attachment")
	att.Name = "BallDribbleAttachment"
	att.Parent = root
	state.dribbleAtt = att

	align.Attachment1 = att
	align.Enabled = true
	state.owner = player
	state.curveUntil = 0
	state.priorityPlayer = nil
	ball:SetAttribute("OwnerUserId", player.UserId)
	-- Физику мяча считает владелец: дриблинг без задержек
	pcall(ball.SetNetworkOwner, ball, player)
end

-- Отпустить мяч и задать ему скорость (на сервере, чтобы видели все одинаково)
local function kickBall(player, velocity, blockTime)
	release()
	state.lastKicker = player
	state.kickerBlockUntil = now() + blockTime
	ball.AssemblyLinearVelocity = velocity
	playKick()
end

local function resetBall()
	release()
	ball.AssemblyLinearVelocity = Vector3.zero
	ball.AssemblyAngularVelocity = Vector3.zero
	ball.CFrame = CFrame.new(Config.BallSpawn)
end

---------------------------------------------------------------------
-- Финты: функция смещения мяча относительно игрока (alpha 0..1)
-- x вправо, z назад (вперёд = -z)
---------------------------------------------------------------------
local feintOffsets = {
	Stepover = function(a, d, y)
		return Vector3.new(math.sin(a * math.pi * 4) * 1.2, y, -d)
	end,
	Roulette = function(a, d, y)
		local ang = a * math.pi * 2
		return Vector3.new(math.sin(ang) * d, y, -math.cos(ang) * d)
	end,
	Elastico = function(a, d, y)
		local x
		if a < 0.35 then
			x = (a / 0.35) * 1.8 -- выносим вправо
		elseif a < 0.55 then
			x = 1.8 - ((a - 0.35) / 0.2) * 4.0 -- резко влево
		else
			x = -2.2 + ((a - 0.55) / 0.45) * 2.2 -- возвращаем
		end
		return Vector3.new(x, y, -d)
	end,
	Cruyff = function(a, d, y)
		-- мяч убираем под себя, клиент разворачивается
		return Vector3.new(0, y, -d * (1 - math.sin(a * math.pi) * 0.8))
	end,
}

---------------------------------------------------------------------
-- Утилиты валидации
---------------------------------------------------------------------
local function isFinite(n)
	return typeof(n) == "number" and n == n and math.abs(n) < 1e6
end

local function num(v, min, max, default)
	if not isFinite(v) then return default end
	return math.clamp(v, min, max)
end

local function flatDir(v, fallback)
	if typeof(v) ~= "Vector3" or not (isFinite(v.X) and isFinite(v.Y) and isFinite(v.Z)) then
		v = fallback
	end
	local flat = Vector3.new(v.X, 0, v.Z)
	if flat.Magnitude < 0.01 then
		flat = Vector3.new(fallback.X, 0, fallback.Z)
	end
	return flat.Unit
end

local function sameTeamOrNoTeams(a, b)
	if not a.Team or a.Neutral then return true end
	return a.Team == b.Team
end

---------------------------------------------------------------------
-- Действия
---------------------------------------------------------------------
local function doShoot(player, root, data)
	if not useCooldown(player, "Shoot", Config.Shot.Cooldown) then return end
	local cfg = Config.Shot
	local power = num(data.power, 0, 1, 0.5)
	local dir = flatDir(data.dir, root.CFrame.LookVector)
	local speed = cfg.MinSpeed + (cfg.MaxSpeed - cfg.MinSpeed) * power
	local lift = cfg.MinLift + (cfg.MaxLift - cfg.MinLift) * power
	state.curve = num(data.curve, -1, 1, 0)
	state.curveUntil = now() + Config.Curve.Duration
	kickBall(player, dir * speed + Vector3.new(0, lift, 0), Config.KickerBlockTime)
end

local function doPass(player, root, data)
	if not useCooldown(player, "Pass", Config.Pass.Cooldown) then return end
	local cfg = Config.Pass
	local dir = flatDir(data.dir, root.CFrame.LookVector)

	-- Автонаведение на ближайшего игрока в конусе
	local best, bestScore = nil, math.huge
	local cosLimit = math.cos(math.rad(cfg.AimAngle))
	for _, other in ipairs(Players:GetPlayers()) do
		if other ~= player and sameTeamOrNoTeams(player, other) then
			local _, _, oRoot = getCharParts(other)
			if oRoot then
				local to = oRoot.Position - root.Position
				local flat = Vector3.new(to.X, 0, to.Z)
				local dist = flat.Magnitude
				if dist > 3 and dist <= cfg.MaxRange then
					local cosA = flat.Unit:Dot(dir)
					if cosA >= cosLimit then
						local score = dist * (2 - cosA)
						if score < bestScore then
							best, bestScore = oRoot, score
						end
					end
				end
			end
		end
	end

	local speed = cfg.MinSpeed + 20
	if best then
		local to = best.Position - ball.Position
		local dist = Vector3.new(to.X, 0, to.Z).Magnitude
		speed = math.clamp(dist * 0.9 + 25, cfg.MinSpeed, cfg.MaxSpeed)
		-- упреждение: пас на ход
		local lead = best.Position + best.AssemblyLinearVelocity * (dist / speed)
		local flat = Vector3.new(lead.X - ball.Position.X, 0, lead.Z - ball.Position.Z)
		if flat.Magnitude > 0.1 then
			dir = flat.Unit
		end
	end
	state.curveUntil = 0
	kickBall(player, dir * speed + Vector3.new(0, cfg.Lift, 0), Config.KickerBlockTime)
end

local function doLob(player, root, data)
	if not useCooldown(player, "Lob", Config.Lob.Cooldown) then return end
	local cfg = Config.Lob
	local power = num(data.power, 0, 1, 0.5)
	local dir = flatDir(data.dir, root.CFrame.LookVector)
	local speed = cfg.MinSpeed + (cfg.MaxSpeed - cfg.MinSpeed) * power
	state.curve = num(data.curve, -1, 1, 0) * 0.5
	state.curveUntil = now() + Config.Curve.Duration
	kickBall(player, dir * speed + Vector3.new(0, speed * cfg.LiftRatio, 0), Config.KickerBlockTime)
end

local function doFeint(player, root, name)
	local cfg = Config.Feints[name]
	if state.feint then return end
	if not useCooldown(player, name, cfg.Cooldown) then return end

	immuneUntil[player] = now() + (cfg.Immune or 0)

	if cfg.Kick then
		local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z).Unit
		kickBall(player, look * cfg.Kick.Forward + Vector3.new(0, cfg.Kick.Up, 0), 0.2)
		state.curveUntil = 0
		state.priorityPlayer = player
		state.priorityUntil = now() + cfg.Kick.Priority
	else
		state.feint = { name = name, start = now(), duration = cfg.Duration }
	end
end

local function doTackle(player, root)
	if state.owner == player then return end
	if not useCooldown(player, "Tackle", Config.Tackle.Cooldown) then return end

	local victim = state.owner
	if not victim then return end
	local _, _, vRoot = getCharParts(victim)
	if not vRoot then return end
	if (vRoot.Position - root.Position).Magnitude > Config.Tackle.Range + 1.5 then return end -- +1.5 на пинг

	if (immuneUntil[victim] or 0) > now() then
		effectEvent:FireClient(player, "TackleFailed")
		effectEvent:FireClient(victim, "Dodged")
		return
	end

	local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z).Unit
	kickBall(victim, look * Config.Tackle.KnockSpeed + Vector3.new(0, 4, 0), Config.Tackle.StunTime)
	state.priorityPlayer = player
	state.priorityUntil = now() + 0.4
	effectEvent:FireClient(victim, "Stunned", Config.Tackle.StunTime)
	effectEvent:FireClient(player, "TackleWon")
end

actionEvent.OnServerEvent:Connect(function(player, action, data)
	if typeof(action) ~= "string" then return end
	if typeof(data) ~= "table" then data = {} end
	local _, _, root = getCharParts(player)
	if not root then return end

	if action == "Tackle" then
		doTackle(player, root)
		return
	end

	if state.owner ~= player then return end

	if action == "Shoot" then
		doShoot(player, root, data)
	elseif action == "Pass" then
		doPass(player, root, data)
	elseif action == "Lob" then
		doLob(player, root, data)
	elseif Config.Feints[action] then
		doFeint(player, root, action)
	end
end)

---------------------------------------------------------------------
-- Главный цикл
---------------------------------------------------------------------
RunService.Heartbeat:Connect(function(dt)
	local t = now()

	if ball.Position.Y < Config.ResetY then
		resetBall()
		return
	end

	local owner = state.owner
	if owner then
		local _, hum, root = getCharParts(owner)
		if not root or not state.dribbleAtt or state.dribbleAtt.Parent ~= root
			or (ball.Position - root.Position).Magnitude > Config.LoseBallDistance then
			release()
		else
			-- Позиция мяча у ног
			local speed = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude
			local d = Config.DribbleDistance + speed * Config.DribbleSpeedLead
			local y = groundOffset(hum, root) + RADIUS + 0.05
			local offset = Vector3.new(0, y, -d)

			local feint = state.feint
			if feint then
				local a = (t - feint.start) / feint.duration
				if a >= 1 then
					state.feint = nil
				else
					offset = feintOffsets[feint.name](a, d, y)
				end
			end
			state.dribbleAtt.Position = offset
		end
		trail.Enabled = false
		return
	end

	-- Мяч свободен: подкрутка
	local vel = ball.AssemblyLinearVelocity
	if t < state.curveUntil and state.curve ~= 0 then
		local flat = Vector3.new(vel.X, 0, vel.Z)
		if flat.Magnitude > 8 then
			local side = flat.Unit:Cross(Vector3.yAxis) -- вправо относительно полёта
			ball.AssemblyLinearVelocity = vel + side * state.curve * Config.Curve.Accel * dt
		end
	end
	trail.Enabled = vel.Magnitude > 45

	-- Подбор
	local best, bestDist = nil, math.huge
	for _, player in ipairs(Players:GetPlayers()) do
		local _, hum, root = getCharParts(player)
		if root then
			local blocked = (player == state.lastKicker and t < state.kickerBlockUntil)
				or (state.priorityPlayer and t < state.priorityUntil and player ~= state.priorityPlayer)
			if not blocked then
				local diff = ball.Position - root.Position
				local horiz = Vector3.new(diff.X, 0, diff.Z).Magnitude
				local height = ball.Position.Y - (root.Position.Y + groundOffset(hum, root))
				if horiz <= Config.PickupRange and height < Config.PickupHeight and height > -2 and horiz < bestDist then
					best, bestDist = player, horiz
				end
			end
		end
	end
	if best then
		giveTo(best)
	end
end)

---------------------------------------------------------------------
-- Игроки
---------------------------------------------------------------------
local function onCharacter(player, char)
	for _, part in ipairs(char:GetDescendants()) do
		setCharGroup(part)
	end
	char.DescendantAdded:Connect(setCharGroup)
	if state.owner == player then
		release()
	end
end

local function onPlayer(player)
	player.CharacterAdded:Connect(function(char)
		onCharacter(player, char)
	end)
	if player.Character then
		onCharacter(player, player.Character)
	end
end

Players.PlayerAdded:Connect(onPlayer)
for _, p in ipairs(Players:GetPlayers()) do
	onPlayer(p)
end

Players.PlayerRemoving:Connect(function(player)
	if state.owner == player then
		release()
	end
	if state.lastKicker == player then state.lastKicker = nil end
	if state.priorityPlayer == player then state.priorityPlayer = nil end
	immuneUntil[player] = nil
	cooldowns[player] = nil
end)
