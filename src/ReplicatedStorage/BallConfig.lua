-- BallConfig (ModuleScript в ReplicatedStorage)
-- Все настройки мяча в одном месте. Общие для сервера и клиента.

local Config = {}

-- Мяч
Config.BallName = "SoccerBall"
Config.BallSize = 2
Config.BallColor = Color3.fromRGB(245, 245, 245)
Config.BallSpawn = Vector3.new(0, 6, 0) -- куда ставить мяч при старте / если упал с карты
Config.ResetY = -50 -- ниже этой высоты мяч возвращается на спавн
Config.KickSoundId = "" -- например "rbxassetid://123456"; пусто = без звука

-- Подбор и ведение
Config.PickupRange = 3.6 -- по горизонтали от игрока
Config.PickupHeight = 4.5 -- мяч выше этого над землёй не подбирается (летит над головой)
Config.DribbleDistance = 2.3 -- насколько мяч впереди ног
Config.DribbleSpeedLead = 0.035 -- на бегу мяч чуть дальше (studs на 1 stud/s скорости)
Config.DribbleResponsiveness = 45
Config.DribbleMaxForce = 30000
Config.LoseBallDistance = 12 -- если мяч застрял дальше этого, владение теряется

-- Удары
Config.Shot = {
	MinSpeed = 55,
	MaxSpeed = 125,
	MinLift = 5,
	MaxLift = 26,
	ChargeTime = 1.0, -- сколько держать для максимальной силы
	Cooldown = 0.4,
}
Config.Pass = {
	MinSpeed = 35,
	MaxSpeed = 85,
	Lift = 2,
	AimAngle = 40, -- автонаведение на игрока в этом конусе (градусы)
	MaxRange = 140,
	Cooldown = 0.4,
}
Config.Lob = {
	MinSpeed = 40,
	MaxSpeed = 75,
	LiftRatio = 0.8, -- подъём = скорость * LiftRatio
	Cooldown = 0.5,
}
Config.Curve = {
	Accel = 55, -- боковое ускорение подкрутки (studs/s²) при полном отклонении
	Duration = 1.1,
}
Config.KickerBlockTime = 0.6 -- после удара ударивший не может сразу подобрать мяч

-- Отбор
Config.Tackle = {
	Range = 6.5,
	Cooldown = 1.5,
	StunTime = 0.9,
	StunSpeedMul = 0.45,
	KnockSpeed = 26, -- с какой скоростью выбивается мяч
	DashSpeed = 40, -- рывок подкатом (клиент)
	DashTime = 0.2,
}

-- Скорость игрока
Config.SprintMul = 1.4
Config.DribbleSpeedMul = 0.95

-- Финты. Порядок = порядок кнопок.
-- Immune: сколько секунд мяч нельзя отобрать.
-- SpeedBoost/BoostTime: ускорение у клиента. Dash: рывок у клиента.
Config.FeintOrder = { "Stepover", "Roulette", "Elastico", "Cruyff", "Rainbow", "PushRun" }
Config.Feints = {
	Stepover = {
		Label = "Ножницы",
		Key = Enum.KeyCode.Z,
		Gamepad = Enum.KeyCode.DPadUp,
		Duration = 0.6,
		Cooldown = 2.0,
		Immune = 0.6,
		SpeedBoost = 6,
		BoostTime = 0.9,
	},
	Roulette = {
		Label = "Рулетка",
		Key = Enum.KeyCode.X,
		Gamepad = Enum.KeyCode.DPadRight,
		Duration = 0.55,
		Cooldown = 3.0,
		Immune = 0.65,
		SpeedBoost = 4,
		BoostTime = 0.8,
	},
	Elastico = {
		Label = "Эластико",
		Key = Enum.KeyCode.C,
		Gamepad = Enum.KeyCode.DPadDown,
		Duration = 0.55,
		Cooldown = 3.0,
		Immune = 0.5,
		Dash = { Side = -1, Speed = 42, Delay = 0.22, Time = 0.18 }, -- Side -1 = влево
	},
	Cruyff = {
		Label = "Кройф",
		Key = Enum.KeyCode.V,
		Gamepad = Enum.KeyCode.DPadLeft,
		Duration = 0.35,
		Cooldown = 2.5,
		Immune = 0.4,
		Turn = true, -- разворот на 180°
		SpeedBoost = 5,
		BoostTime = 0.6,
	},
	Rainbow = {
		Label = "Радуга",
		Key = Enum.KeyCode.B,
		Gamepad = Enum.KeyCode.ButtonL1,
		Cooldown = 4.0,
		Immune = 0,
		Kick = { Forward = 20, Up = 34, Priority = 1.4 }, -- подброс над соперником
		SpeedBoost = 6,
		BoostTime = 1.2,
	},
	PushRun = {
		Label = "Прокидка",
		Key = Enum.KeyCode.N,
		Gamepad = Enum.KeyCode.ButtonR1,
		Cooldown = 3.0,
		Immune = 0,
		Kick = { Forward = 46, Up = 2, Priority = 0.9 },
		SpeedBoost = 10,
		BoostTime = 1.3,
	},
}

-- Управление
Config.Keys = {
	Shoot = { Enum.KeyCode.F, Enum.KeyCode.ButtonR2 },
	Pass = { Enum.KeyCode.E, Enum.KeyCode.ButtonX },
	Lob = { Enum.KeyCode.R, Enum.KeyCode.ButtonY },
	Tackle = { Enum.KeyCode.Q, Enum.KeyCode.ButtonB },
	Sprint = { Enum.KeyCode.LeftShift, Enum.KeyCode.ButtonL2 },
}

return Config
