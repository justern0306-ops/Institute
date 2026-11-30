-- BallClient (LocalScript в StarterPlayer > StarterPlayerScripts)
-- Кнопки на экране (ПК / телефон / геймпад), зарядка удара, движения финтов.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local Config = require(ReplicatedStorage:WaitForChild("BallConfig"))
local remotes = ReplicatedStorage:WaitForChild("BallRemotes")
local actionEvent = remotes:WaitForChild("BallAction")
local effectEvent = remotes:WaitForChild("BallEffect")
local ball = workspace:WaitForChild(Config.BallName)

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

---------------------------------------------------------------------
-- Персонаж
---------------------------------------------------------------------
local function getChar()
	local char = player.Character
	if not char then return nil end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart")
	if not hum or not root or hum.Health <= 0 then return nil end
	return char, hum, root
end

local function hasBall()
	return ball:GetAttribute("OwnerUserId") == player.UserId
end

local function flatCameraLook()
	local look = camera.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.01 then
		local _, _, root = getChar()
		return root and root.CFrame.LookVector or Vector3.new(0, 0, -1)
	end
	return flat.Unit
end

-- Подкрутка: зажатое A/D (или стик вбок) во время удара
local function getCurve()
	local _, hum = getChar()
	if not hum then return 0 end
	local right = camera.CFrame.RightVector
	right = Vector3.new(right.X, 0, right.Z)
	if right.Magnitude < 0.01 then return 0 end
	local c = hum.MoveDirection:Dot(right.Unit)
	if math.abs(c) < 0.3 then return 0 end
	return math.clamp(c, -1, 1)
end

---------------------------------------------------------------------
-- Скорость: спринт, ускорения финтов, оглушение
---------------------------------------------------------------------
local baseSpeed = 16
local sprinting = false
local boostAmount, boostUntil = 0, 0
local stunUntil = 0

local function onCharacterAdded(char)
	local hum = char:WaitForChild("Humanoid")
	baseSpeed = hum.WalkSpeed
	boostUntil, stunUntil = 0, 0
end
player.CharacterAdded:Connect(onCharacterAdded)
if player.Character then
	task.spawn(onCharacterAdded, player.Character)
end

local function boost(amount, time)
	boostAmount = amount
	boostUntil = os.clock() + time
end

local function dash(dir, speed, duration)
	local _, _, root = getChar()
	if not root then return end
	local att = root:FindFirstChild("RootAttachment") or root:FindFirstChildOfClass("Attachment")
	if not att then
		att = Instance.new("Attachment")
		att.Parent = root
	end
	local lv = Instance.new("LinearVelocity")
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	lv.PrimaryTangentAxis = Vector3.xAxis
	lv.SecondaryTangentAxis = Vector3.zAxis
	lv.PlaneVelocity = Vector2.new(dir.X * speed, dir.Z * speed)
	lv.MaxForce = 1e5
	lv.Parent = root
	Debris:AddItem(lv, duration)
end

---------------------------------------------------------------------
-- UI
---------------------------------------------------------------------
local isTouch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled

local gui = Instance.new("ScreenGui")
gui.Name = "BallControls"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = player:WaitForChild("PlayerGui")

local scale = Instance.new("UIScale")
scale.Parent = gui
local function updateScale()
	local h = camera.ViewportSize.Y
	scale.Scale = math.clamp(h / 900, 0.6, 1.2)
end
updateScale()
camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)

local root = Instance.new("Frame")
root.Name = "Cluster"
root.AnchorPoint = Vector2.new(1, 1)
root.Position = UDim2.new(1, -20, 1, -20)
root.Size = UDim2.fromOffset(330, 380)
root.BackgroundTransparency = 1
root.Parent = gui

local COLORS = {
	shoot = Color3.fromRGB(230, 70, 70),
	pass = Color3.fromRGB(60, 150, 235),
	lob = Color3.fromRGB(150, 100, 230),
	tackle = Color3.fromRGB(240, 150, 40),
	sprint = Color3.fromRGB(70, 190, 110),
	feint = Color3.fromRGB(40, 40, 52),
}

local function keyName(list)
	if isTouch or not list then return "" end
	for _, k in ipairs(list) do
		if k.Name:sub(1, 6) ~= "Button" and k.Name:sub(1, 4) ~= "DPad" then
			return k == Enum.KeyCode.LeftShift and "Shift" or k.Name
		end
	end
	return ""
end

local buttons = {} -- [action] = { button, overlay, readyAt, duration, needsBall }

local function makeButton(action, label, hint, color, pos, size, needsBall)
	local b = Instance.new("TextButton")
	b.Name = action
	b.AutoButtonColor = false
	b.Text = ""
	b.Position = pos
	b.Size = UDim2.fromOffset(size, size)
	b.AnchorPoint = Vector2.new(0.5, 0.5)
	b.BackgroundColor3 = color
	b.BackgroundTransparency = 0.15
	b.Parent = root

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = b

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.new(1, 1, 1)
	stroke.Transparency = 0.5
	stroke.Thickness = 2
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = b

	-- Заливка кулдауна
	local overlay = Instance.new("Frame")
	overlay.Name = "Cooldown"
	overlay.BackgroundColor3 = Color3.new(0, 0, 0)
	overlay.BackgroundTransparency = 0.45
	overlay.AnchorPoint = Vector2.new(0, 1)
	overlay.Position = UDim2.fromScale(0, 1)
	overlay.Size = UDim2.fromScale(1, 0)
	overlay.BorderSizePixel = 0
	overlay.ZIndex = 2
	overlay.Parent = b
	local oc = corner:Clone()
	oc.Parent = overlay

	local text = Instance.new("TextLabel")
	text.BackgroundTransparency = 1
	text.Size = UDim2.fromScale(1, 1)
	text.Font = Enum.Font.GothamBold
	text.Text = label
	text.TextColor3 = Color3.new(1, 1, 1)
	text.TextScaled = true
	text.ZIndex = 3
	text.Parent = b
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0.14, 0)
	pad.PaddingRight = UDim.new(0.14, 0)
	pad.PaddingTop = UDim.new(0.3, 0)
	pad.PaddingBottom = UDim.new(0.3, 0)
	pad.Parent = text

	if hint ~= "" then
		local h = Instance.new("TextLabel")
		h.BackgroundTransparency = 1
		h.AnchorPoint = Vector2.new(0.5, 0)
		h.Position = UDim2.fromScale(0.5, 0.72)
		h.Size = UDim2.fromScale(0.6, 0.2)
		h.Font = Enum.Font.Gotham
		h.Text = hint
		h.TextColor3 = Color3.fromRGB(230, 230, 230)
		h.TextScaled = true
		h.ZIndex = 3
		h.Parent = b
	end

	local bscale = Instance.new("UIScale")
	bscale.Parent = b

	buttons[action] = { button = b, overlay = overlay, readyAt = 0, duration = 1, needsBall = needsBall, stroke = stroke, scale = bscale }
	return b
end

-- Основные кнопки (позиции внутри Cluster 330x380)
makeButton("Shoot", "УДАР", keyName(Config.Keys.Shoot), COLORS.shoot, UDim2.fromOffset(265, 315), 110, true)
makeButton("Pass", "ПАС", keyName(Config.Keys.Pass), COLORS.pass, UDim2.fromOffset(150, 335), 76, true)
makeButton("Lob", "НАВЕС", keyName(Config.Keys.Lob), COLORS.lob, UDim2.fromOffset(285, 200), 76, true)
makeButton("Tackle", "ОТБОР", keyName(Config.Keys.Tackle), COLORS.tackle, UDim2.fromOffset(170, 235), 76, false)
makeButton("Sprint", "БЕГ", keyName(Config.Keys.Sprint), COLORS.sprint, UDim2.fromOffset(50, 335), 70, nil)

-- Финты: сетка 3x2 сверху
for i, name in ipairs(Config.FeintOrder) do
	local cfg = Config.Feints[name]
	local col = (i - 1) % 3
	local row = math.floor((i - 1) / 3)
	makeButton(
		name,
		cfg.Label,
		isTouch and "" or cfg.Key.Name,
		COLORS.feint,
		UDim2.fromOffset(60 + col * 92, 40 + row * 80),
		70,
		true
	)
end

-- Шкала силы удара
local powerBack = Instance.new("Frame")
powerBack.Name = "Power"
powerBack.AnchorPoint = Vector2.new(0.5, 1)
powerBack.Position = UDim2.fromOffset(265, 250)
powerBack.Size = UDim2.fromOffset(110, 12)
powerBack.BackgroundColor3 = Color3.fromRGB(20, 20, 20)
powerBack.BackgroundTransparency = 0.3
powerBack.Visible = false
powerBack.Parent = root
Instance.new("UICorner", powerBack).CornerRadius = UDim.new(0.5, 0)
local powerFill = Instance.new("Frame")
powerFill.Size = UDim2.fromScale(0, 1)
powerFill.BorderSizePixel = 0
powerFill.Parent = powerBack
Instance.new("UICorner", powerFill).CornerRadius = UDim.new(0.5, 0)

-- Сообщения
local status = Instance.new("TextLabel")
status.AnchorPoint = Vector2.new(0.5, 1)
status.Position = UDim2.new(0.5, 0, 1, -140)
status.Size = UDim2.fromOffset(360, 36)
status.BackgroundTransparency = 1
status.Font = Enum.Font.GothamBlack
status.TextColor3 = Color3.new(1, 1, 1)
status.TextStrokeTransparency = 0.4
status.TextScaled = true
status.Text = ""
status.Parent = gui
local statusToken = 0
local function flash(text, color)
	statusToken += 1
	local token = statusToken
	status.Text = text
	status.TextColor3 = color or Color3.new(1, 1, 1)
	task.delay(1.2, function()
		if statusToken == token then status.Text = "" end
	end)
end

---------------------------------------------------------------------
-- Кулдауны (копия серверных — только для отображения)
---------------------------------------------------------------------
local function cooldownOf(action)
	if action == "Shoot" then return Config.Shot.Cooldown end
	if action == "Pass" then return Config.Pass.Cooldown end
	if action == "Lob" then return Config.Lob.Cooldown end
	if action == "Tackle" then return Config.Tackle.Cooldown end
	local f = Config.Feints[action]
	return f and f.Cooldown or 0
end

local function ready(action)
	local b = buttons[action]
	return not b or os.clock() >= b.readyAt
end

local function startCooldown(action)
	local b = buttons[action]
	if not b then return end
	b.duration = cooldownOf(action)
	b.readyAt = os.clock() + b.duration
end

local function pulse(action)
	local b = buttons[action]
	if not b then return end
	b.scale.Scale = 0.88
	task.delay(0.08, function()
		b.scale.Scale = 1
	end)
end

---------------------------------------------------------------------
-- Действия
---------------------------------------------------------------------
local charging = nil -- { action, start, input }

local function chargePower()
	if not charging then return 0 end
	return math.clamp((os.clock() - charging.start) / Config.Shot.ChargeTime, 0, 1)
end

local function beginCharge(action, input)
	if charging or not hasBall() or not ready(action) then return end
	charging = { action = action, start = os.clock(), input = input }
end

local function releaseCharge()
	if not charging then return end
	local action = charging.action
	local power = chargePower()
	charging = nil
	if not hasBall() then return end
	actionEvent:FireServer(action, { power = power, dir = flatCameraLook(), curve = getCurve() })
	startCooldown(action)
	pulse(action)
end

local function doPass()
	if not hasBall() or not ready("Pass") then return end
	actionEvent:FireServer("Pass", { dir = flatCameraLook() })
	startCooldown("Pass")
	pulse("Pass")
end

local function doTackle()
	if hasBall() or not ready("Tackle") then return end
	local _, _, r = getChar()
	if not r then return end
	actionEvent:FireServer("Tackle")
	dash(Vector3.new(r.CFrame.LookVector.X, 0, r.CFrame.LookVector.Z).Unit, Config.Tackle.DashSpeed, Config.Tackle.DashTime)
	startCooldown("Tackle")
	pulse("Tackle")
end

local function doFeint(name)
	local cfg = Config.Feints[name]
	if not cfg or not hasBall() or not ready(name) then return end
	local _, _, r = getChar()
	if not r then return end

	actionEvent:FireServer(name)
	startCooldown(name)
	pulse(name)
	flash(cfg.Label .. "!", Color3.fromRGB(255, 230, 120))

	if cfg.SpeedBoost then
		boost(cfg.SpeedBoost, cfg.BoostTime or 0.8)
	end
	if cfg.Turn then
		r.CFrame = r.CFrame * CFrame.Angles(0, math.pi, 0)
	end
	if cfg.Dash then
		local d = cfg.Dash
		task.delay(d.Delay or 0, function()
			local _, _, r2 = getChar()
			if not r2 then return end
			local right = r2.CFrame.RightVector
			dash(Vector3.new(right.X, 0, right.Z).Unit * d.Side, d.Speed, d.Time)
		end)
	end
end

local function press(action, input)
	if action == "Shoot" or action == "Lob" then
		beginCharge(action, input)
	elseif action == "Pass" then
		doPass()
	elseif action == "Tackle" then
		doTackle()
	elseif action == "Sprint" then
		sprinting = not isTouch and true or not sprinting -- на телефоне — переключатель
	elseif Config.Feints[action] then
		doFeint(action)
	end
end

local function unpress(action, input)
	if (action == "Shoot" or action == "Lob") and charging and charging.action == action then
		releaseCharge()
	elseif action == "Sprint" and not isTouch then
		sprinting = false
	end
end

---------------------------------------------------------------------
-- Ввод: кнопки на экране
---------------------------------------------------------------------
for action, b in pairs(buttons) do
	b.button.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			press(action, input)
		end
	end)
	b.button.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			unpress(action, input)
		end
	end)
end

---------------------------------------------------------------------
-- Ввод: клавиатура и геймпад
---------------------------------------------------------------------
local keyMap = {}
for action, list in pairs(Config.Keys) do
	for _, k in ipairs(list) do
		keyMap[k] = action
	end
end
for name, cfg in pairs(Config.Feints) do
	keyMap[cfg.Key] = name
	if cfg.Gamepad then keyMap[cfg.Gamepad] = name end
end

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then return end
	local action = keyMap[input.KeyCode]
	if action then
		if action == "Sprint" then
			sprinting = true
		else
			press(action, input)
		end
	end
end)

UserInputService.InputEnded:Connect(function(input)
	-- Отпустили палец за пределами кнопки — всё равно бьём
	if charging and charging.input == input then
		releaseCharge()
		return
	end
	local action = keyMap[input.KeyCode]
	if action == "Sprint" then
		sprinting = false
	elseif action then
		unpress(action, input)
	end
end)

---------------------------------------------------------------------
-- Эффекты с сервера
---------------------------------------------------------------------
effectEvent.OnClientEvent:Connect(function(kind, value)
	if kind == "Stunned" then
		stunUntil = os.clock() + (tonumber(value) or 0.8)
		charging = nil
		flash("Мяч отобрали!", Color3.fromRGB(255, 110, 110))
	elseif kind == "TackleFailed" then
		flash("Финт! Отбор не прошёл", Color3.fromRGB(255, 170, 80))
	elseif kind == "TackleWon" then
		flash("Отбор!", Color3.fromRGB(120, 255, 140))
	elseif kind == "Dodged" then
		flash("Обвёл!", Color3.fromRGB(120, 220, 255))
	end
end)

local hadBall = false
ball:GetAttributeChangedSignal("OwnerUserId"):Connect(function()
	local now = hasBall()
	if now and not hadBall then
		flash("Мяч у тебя", Color3.fromRGB(255, 255, 255))
	end
	if not now then
		charging = nil
	end
	hadBall = now
end)

---------------------------------------------------------------------
-- Каждый кадр: скорость, шкала, состояние кнопок
---------------------------------------------------------------------
RunService.RenderStepped:Connect(function()
	local t = os.clock()
	local owns = hasBall()
	local _, hum = getChar()

	if hum then
		local speed = baseSpeed
		if sprinting then speed *= Config.SprintMul end
		if owns then speed *= Config.DribbleSpeedMul end
		if t < boostUntil then speed += boostAmount end
		if t < stunUntil then speed *= Config.Tackle.StunSpeedMul end
		hum.WalkSpeed = speed
	end

	-- Зарядка
	if charging then
		local p = chargePower()
		powerBack.Visible = true
		powerFill.Size = UDim2.fromScale(p, 1)
		powerFill.BackgroundColor3 = Color3.fromRGB(80, 220, 90):Lerp(Color3.fromRGB(240, 60, 50), p)
		-- автоудар, если держат слишком долго
		if t - charging.start > Config.Shot.ChargeTime + 0.8 then
			releaseCharge()
		end
	else
		powerBack.Visible = false
	end

	-- Кнопки
	for action, b in pairs(buttons) do
		local left = math.max(0, b.readyAt - t)
		b.overlay.Size = UDim2.fromScale(1, b.duration > 0 and left / b.duration or 0)
		local active
		if b.needsBall == nil then
			active = true
			b.stroke.Transparency = sprinting and 0 or 0.5
		else
			active = (b.needsBall == owns)
		end
		b.button.BackgroundTransparency = active and 0.15 or 0.7
	end
end)
