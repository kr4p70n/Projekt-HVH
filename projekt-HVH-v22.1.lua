--[[
   ___  ___  ____     _________________   __ ___   ____ __
  / _ \/ _ \/ __ \__ / / __/ //_/_  __/  / // / | / / // /
 / ___/ , _/ /_/ / // / _// ,<   / /    / _  /| |/ / _  / 
/_/  /_/|_|\____/\___/___/_/|_| /_/    /_//_/ |___/_//_/  
                                                          
                     by kr4p70n  (v22.1)
]]

--========================================================
-- SERWISY
--========================================================
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Lighting = game:GetService("Lighting")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

print("[Projekt HVH] boot...")
local player = Players.LocalPlayer
if not player then
	warn("[Projekt HVH] Brak LocalPlayer - poczekaj az gracz zaladuje sie do gry.")
	return
end
print("[Projekt HVH] LocalPlayer OK: " .. tostring(player.Name) .. " (" .. tostring(player.UserId) .. ")")

-- Allowlista (dla executorów domyślnie WYŁĄCZONA)
local ALLOWED_USER_IDS = { [4027597686] = true }

-- Wklej tu ID swojej animacji "patrzenia w ziemię" (sam numer albo rbxassetid://...).
-- Zostaw "" jeśli wolisz wpisywać je w menu w grze (Misc > Anti-aim animation).
local DEFAULT_LEAN_ANIM_ID = "79480770273758"
local ENFORCE_ALLOWLIST = false   -- ustaw true tylko jeśli chcesz blokować innych
if ENFORCE_ALLOWLIST and not ALLOWED_USER_IDS[player.UserId] then
	warn("[Projekt HVH] ZABLOKOWANE: Twoje UserId to " .. tostring(player.UserId)
		.. " - dopisz je do ALLOWED_USER_IDS albo ustaw ENFORCE_ALLOWLIST = false.")
	return
end
print("[Projekt HVH] start (UserId " .. tostring(player.UserId) .. ")")

-- Staff: UserId osób, które mają być oznaczane jako staff / admini (opcjonalnie)
local STAFF_USER_IDS = {}
-- Grupa ze staffem (0 = użyj grupy-właściciela gry, jeśli gra należy do grupy)
local STAFF_GROUP_ID = 0

-- Własny config zapisany w skrypcie: wklej tu kod z "Generate config code" (Settings > Config).
local DEFAULT_CONFIG = [==[]==]

local playerGui = player:FindFirstChild("PlayerGui") or player:WaitForChild("PlayerGui", 10)
if not playerGui then
	warn("[Projekt HVH] Nie znaleziono PlayerGui.")
	return
end

--========================================================
-- POŁĄCZENIA (do sprzątania przy Unload)
--========================================================
local conns = {}
local function track(c)
	conns[#conns + 1] = c
	return c
end

--========================================================
-- MOTYW / NARZĘDZIA  (Aesthetic v2)
--========================================================
local Theme = {
	bg       = Color3.fromRGB(11, 11, 13),
	panel    = Color3.fromRGB(16, 16, 18),
	sidebar  = Color3.fromRGB(14, 11, 12),
	off      = Color3.fromRGB(22, 22, 25),
	line     = Color3.fromRGB(36, 36, 42),
	text     = Color3.fromRGB(238, 238, 242),
	dim      = Color3.fromRGB(132, 132, 140),
	hover    = Color3.fromRGB(38, 20, 23),
	card     = Color3.fromRGB(15, 15, 17),
	selected = Color3.fromRGB(48, 18, 22),
	a2       = Color3.fromRGB(230, 75, 70),
	shift    = 0.04,
}

local accent = Color3.fromRGB(205, 38, 48) -- czerwien
local accentCallbacks = {}

local function onAccent(fn)
	table.insert(accentCallbacks, fn)
	fn()
end

local function reg(inst, prop)
	onAccent(function()
		inst[prop] = accent
	end)
end

local function setAccent(color)
	accent = color
	local h, s, v = color:ToHSV()
	Theme.a2 = Color3.fromHSV((h + Theme.shift) % 1, math.clamp(s, 0.35, 1), v)
	for _, fn in ipairs(accentCallbacks) do
		fn()
	end
end

local function new(class, props, parent)
	local inst = Instance.new(class)
	for k, v in pairs(props) do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

function Theme.accentGradient(parent, rot)
	local g = new("UIGradient", { Rotation = rot or 0 }, parent)
	onAccent(function()
		g.Color = ColorSequence.new(accent, Theme.a2)
	end)
	return g
end

local function stroke(parent, color, thickness)
	if parent:IsA("GuiObject") and not parent:FindFirstChildOfClass("UICorner") then
		new("UICorner", { CornerRadius = UDim.new(0, 7) }, parent)
	end
	return new("UIStroke", {
		Color = color or Theme.line,
		Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

local function gradient(parent, c0, c1, rot)
	return new("UIGradient", { Color = ColorSequence.new(c0, c1), Rotation = rot or 90 }, parent)
end

local function round3(v)
	return math.floor(v * 1000 + 0.5) / 1000
end

local function hover(btn, base, over)
	btn.MouseEnter:Connect(function()
		TweenService:Create(btn, TweenInfo.new(0.12), { BackgroundColor3 = over }):Play()
	end)
	btn.MouseLeave:Connect(function()
		TweenService:Create(btn, TweenInfo.new(0.12), { BackgroundColor3 = base }):Play()
	end)
end

--========================================================
-- STAN: FLAGI / SETTERY / DOMYŚLNE (używane przez configi)
--========================================================
local Flags = {}
local Setters = {}
local Defaults = {}
local FlagOptions = {} -- listy opcji dropdownów, używane przez numeryczny format configów
local capturing = false -- true gdy trwa przypisywanie klawisza
local X = {}              -- moduły dodatkowe (extras / vehicles)
local ignored = {}        -- lista "przyjaciół" (ignorowani przez aimbot, inny kolor ESP)
local applySearch         -- forward declaration (wyszukiwarka / zwijanie sekcji)
local currentQuery = ""

-- IKONY rysowane z ramek (spojny styl, bez glifow tekstowych)
X.icon = function(kind, parent, size)
	local S = size or 20
	local k = S / 20
	local root = new("Frame", { Size = UDim2.fromOffset(S, S), BackgroundTransparency = 1 }, parent)
	local parts, col = {}, Theme.dim
	local function n(v) return math.floor(v * k + 0.5) end
	local function ring(x, y, w, h, t, r)
		local f = new("Frame", {
			Position = UDim2.fromOffset(n(x), n(y)), Size = UDim2.fromOffset(math.max(2, n(w)), math.max(2, n(h))),
			BackgroundTransparency = 1,
		}, root)
		new("UICorner", { CornerRadius = r and UDim.new(0, n(r)) or UDim.new(1, 0) }, f)
		local st = new("UIStroke", { Color = col, Thickness = math.max(1, (t or 1.6) * k) }, f)
		parts[#parts + 1] = { st, "Color" }
	end
	local function bar(x, y, w, h, rot, round)
		local f = new("Frame", {
			Position = UDim2.fromOffset(n(x), n(y)), Size = UDim2.fromOffset(math.max(1, n(w)), math.max(1, n(h))),
			BackgroundColor3 = col, BorderSizePixel = 0, Rotation = rot or 0,
		}, root)
		if round then new("UICorner", { CornerRadius = UDim.new(round, 0) }, f) end
		parts[#parts + 1] = { f, "BackgroundColor3" }
	end

	if kind == "aim" then
		ring(3, 3, 14, 14, 1.6); bar(9, 9, 2, 2, 0, 1)
		bar(9, 1, 2, 4); bar(9, 15, 2, 4); bar(1, 9, 4, 2); bar(15, 9, 4, 2)
	elseif kind == "eye" then
		ring(1, 5, 18, 10, 1.6, 5); bar(7, 7, 6, 6, 0, 1)
	elseif kind == "spark" then
		bar(9, 1, 2, 18, 0, 0.5); bar(1, 9, 18, 2, 0, 0.5); bar(4, 9, 12, 2, 45, 0.5); bar(4, 9, 12, 2, -45, 0.5)
	elseif kind == "globe" then
		ring(2, 2, 16, 16, 1.6); bar(2, 9, 16, 2); ring(6, 2, 8, 16, 1.4)
	elseif kind == "sliders" then
		bar(2, 4, 16, 2, 0, 0.5); bar(2, 9, 16, 2, 0, 0.5); bar(2, 14, 16, 2, 0, 0.5)
		bar(11, 2, 6, 6, 0, 1); bar(3, 7, 6, 6, 0, 1); bar(11, 12, 6, 6, 0, 1)
	elseif kind == "car" then
		ring(5, 3, 10, 7, 1.5, 3); ring(1, 8, 18, 6, 1.5, 2)
		bar(4, 12, 5, 5, 0, 1); bar(11, 12, 5, 5, 0, 1)
	elseif kind == "server" then
		ring(2, 2, 16, 4, 1.5, 2); ring(2, 8, 16, 4, 1.5, 2); ring(2, 14, 16, 4, 1.5, 2)
		bar(5, 3, 2, 2, 0, 1); bar(5, 9, 2, 2, 0, 1); bar(5, 15, 2, 2, 0, 1)
	elseif kind == "user" then
		ring(7, 1, 6, 6, 1.6); ring(3, 10, 14, 8, 1.6, 4)
	elseif kind == "gear" then
		ring(5, 5, 10, 10, 2.2)
		for i = 0, 7 do
			local a = math.rad(i * 45)
			bar(10 + 7.4 * math.cos(a) - 1.6, 10 + 7.4 * math.sin(a) - 1.8, 3.2, 3.6, i * 45)
		end
	elseif kind == "down" then
		bar(9, 2, 2, 14, 0, 0.5); bar(4, 12, 7, 2, 45, 0.5); bar(9, 12, 7, 2, -45, 0.5); bar(3, 17, 14, 2, 0, 0.5)
	elseif kind == "up" then
		bar(9, 4, 2, 14, 0, 0.5); bar(4, 6, 7, 2, -45, 0.5); bar(9, 6, 7, 2, 45, 0.5); bar(3, 1, 14, 2, 0, 0.5)
	elseif kind == "share" then
		bar(13, 2, 5, 5, 0, 1); bar(3, 8, 5, 5, 0, 1); bar(13, 14, 5, 5, 0, 1)
		bar(5, 7, 12, 2, -31, 0.5); bar(5, 13, 12, 2, 31, 0.5)
	elseif kind == "trash" then
		bar(3, 4, 14, 2, 0, 0.5); bar(8, 1, 4, 2, 0, 0.5); ring(5, 7, 10, 10, 1.5, 2)
	elseif kind == "refresh" then
		ring(3, 4, 14, 14, 1.6); bar(11, 1, 7, 2, 0, 0.5); bar(16, 1, 2, 7, 0, 0.5)
	elseif kind == "chevron" then
		bar(3, 9, 8, 2, 45, 0.5); bar(9, 9, 8, 2, -45, 0.5)
	end

	local ic = { root = root, parts = parts }
	function ic.set(c)
		for _, pt in ipairs(parts) do pt[1][pt[2]] = c end
	end
	return ic
end

--========================================================
-- GŁÓWNE OKNO (styl Neverlose / Fatality – lewy sidebar + prawa preview)
--========================================================
local gui = new("ScreenGui", {
	Name = "ProjektHVH",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	DisplayOrder = 100,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, playerGui)

local espFolder = new("Folder", { Name = "ESP" }, gui)
local lineFolder = new("Folder", { Name = "Lines" }, gui)

local uiSound = new("Sound", { SoundId = "rbxasset://sounds/clickfast.wav", Volume = 0.4 }, gui)
local function playUi()
	if Flags.uiSounds then
		uiSound:Play()
	end
end

-- Szersze okno: sidebar | content | preview  (stale w inline, zeby nie zjadac lokalnych rejestrow)
local main = new("Frame", {
	Name = "Main",
	Size = UDim2.fromOffset(900, 570),
	Position = UDim2.new(0.5, -450, 0.5, -285),
	BackgroundColor3 = Theme.bg,
	BorderSizePixel = 0,
	Active = true,
	Visible = false,
	ClipsDescendants = true,
}, gui)
new("UICorner", { CornerRadius = UDim.new(0, 12) }, main)
gradient(main, Color3.fromRGB(13, 13, 14), Color3.fromRGB(8, 8, 9), 90)
do
	local glow = new("UIStroke", {
		Color = Color3.new(1, 1, 1),
		Thickness = 1.2,
		Transparency = 0.45,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, main)
	local g = new("UIGradient", {}, glow)
	onAccent(function()
		g.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, accent),
			ColorSequenceKeypoint.new(0.5, Theme.a2),
			ColorSequenceKeypoint.new(1, accent),
		})
	end)
	X.glowGrad = g
end

local menuBg = new("ImageLabel", {
	Name = "MenuBg",
	Size = UDim2.fromScale(1, 1),
	Position = UDim2.fromScale(0, 0),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Image = "",
	ScaleType = Enum.ScaleType.Crop,
	ImageTransparency = 1,
	ZIndex = 0,
}, main)
new("UICorner", { CornerRadius = UDim.new(0, 12) }, menuBg)

local function applyMenuBg()
	local id = tostring(Flags.menuBgId or ""):gsub("%s+", "")
	local on = Flags.menuBgOn and id ~= "" and id ~= "0"
	if on then
		if not id:find("rbxasset") then
			id = "rbxassetid://" .. id:gsub("%D", "")
		end
		menuBg.Image = id
		menuBg.ImageTransparency = math.clamp(tonumber(Flags.menuBgTrans) or 0.35, 0, 1)
		menuBg.Visible = true
		main.BackgroundTransparency = 0.15
	else
		menuBg.Image = ""
		menuBg.ImageTransparency = 1
		menuBg.Visible = false
		main.BackgroundTransparency = 0
	end
end
X.applyMenuBg = applyMenuBg

-- tlo lewego sidebaru (1:1 rozlana krwistoczerwona poswiata + grafitowy dym)
do
	local sideBack = new("Frame", {
		Name = "SideBack", Size = UDim2.new(0, 210, 1, 0),
		BackgroundColor3 = Color3.fromRGB(11, 8, 9), BorderSizePixel = 0, ClipsDescendants = true,
	}, main)
	new("UICorner", { CornerRadius = UDim.new(0, 12) }, sideBack)
	new("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(58, 10, 14)),
			ColorSequenceKeypoint.new(0.32, Color3.fromRGB(26, 10, 12)),
			ColorSequenceKeypoint.new(0.68, Color3.fromRGB(13, 9, 10)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(8, 7, 8)),
		}),
		Rotation = 135,
	}, sideBack)

	local function makeSoftGlow(parent, size, pos, trans, rot)
		local f = new("Frame", {
			Size = size, Position = pos,
			BackgroundColor3 = accent, BackgroundTransparency = trans, BorderSizePixel = 0, ZIndex = 1,
		}, parent)
		reg(f, "BackgroundColor3")
		new("UICorner", { CornerRadius = UDim.new(1, 0) }, f)
		new("UIGradient", {
			Rotation = rot or 0,
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.08),
				NumberSequenceKeypoint.new(0.45, 0.55),
				NumberSequenceKeypoint.new(0.8, 0.92),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}, f)
		return f
	end

	makeSoftGlow(sideBack, UDim2.fromOffset(340, 340), UDim2.fromOffset(-130, -110), 0.72, 135)
	makeSoftGlow(sideBack, UDim2.fromOffset(290, 290), UDim2.fromOffset(-70, 150), 0.86, 45)
	makeSoftGlow(sideBack, UDim2.fromOffset(310, 310), UDim2.fromOffset(-40, 340), 0.78, 315)

	-- pionowy delikatny bleed przy prawej krawedzi sidebaru
	local edgeGlow = new("Frame", {
		Size = UDim2.new(0, 44, 1, 0), Position = UDim2.new(1, -44, 0, 0),
		BackgroundColor3 = accent, BackgroundTransparency = 0.9, BorderSizePixel = 0, ZIndex = 1,
	}, sideBack)
	reg(edgeGlow, "BackgroundColor3")
	new("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.75, 0.75),
			NumberSequenceKeypoint.new(1, 0.25),
		}),
	}, edgeGlow)

	new("Frame", {
		Size = UDim2.new(0, 1, 1, 0), Position = UDim2.fromOffset(210, 0),
		BackgroundColor3 = Theme.line, BackgroundTransparency = 0.55, BorderSizePixel = 0,
	}, main)
	for _, y in ipairs({ 74, 570 - 74 }) do
		local line = new("Frame", {
			Size = UDim2.fromOffset(176, 1), Position = UDim2.fromOffset(17, y),
			BackgroundColor3 = Color3.fromRGB(215, 195, 197), BorderSizePixel = 0,
		}, main)
		new("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.5, 0.78),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}, line)
	end
end

-- górny accent bar
local topLine = new("Frame", {
	Visible = false,
	Size = UDim2.new(1, 0, 0, 3),
	BorderSizePixel = 0,
	BackgroundColor3 = accent,
}, main)
reg(topLine, "BackgroundColor3")
new("UIGradient", {
	Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.5, 0),
		NumberSequenceKeypoint.new(1, 1),
	}),
}, topLine)

-- pasek tytulu (przeciaganie calego okna)
do
	local titleBar = new("Frame", {
		Size = UDim2.new(1, 0, 0, 80),
		Position = UDim2.fromOffset(0, 2),
		BackgroundTransparency = 1,
		Active = true,
	}, main)
	local titleLbl = new("TextLabel", {
		Size = UDim2.new(0, 210, 0, 76),
		Position = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
		Text = "Projekt HVH",
		TextColor3 = Color3.new(1, 1, 1),
		Font = Enum.Font.GothamBold,
		TextSize = 28,
		TextXAlignment = Enum.TextXAlignment.Center,
	}, titleBar)
	X.crumbIcon = new("Frame", {
		Size = UDim2.fromOffset(10, 10), Position = UDim2.fromOffset(238, 13), BackgroundTransparency = 1,
	}, titleBar)
	X.crumb = new("TextLabel", {
		Size = UDim2.new(1, -278, 0, 24),
		Position = UDim2.fromOffset(260, 8),
		BackgroundTransparency = 1,
		Text = "",
		TextColor3 = Theme.dim,
		Font = Enum.Font.GothamMedium,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, titleBar)
	new("TextLabel", {
		Size = UDim2.new(0, 80, 1, 0),
		Position = UDim2.fromOffset(160, 0),
		BackgroundTransparency = 1,
		Text = "v21",
		Visible = false,
		TextColor3 = Theme.dim,
		Font = Enum.Font.Gotham,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, titleBar)
	local dragging, dragStart, startPos
	titleBar.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			dragStart = input.Position
			startPos = main.Position
			input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then
					dragging = false
				end
			end)
		end
	end)
	track(UIS.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch) then
			local d = input.Position - dragStart
			main.Position = UDim2.new(
				startPos.X.Scale, startPos.X.Offset + d.X,
				startPos.Y.Scale, startPos.Y.Offset + d.Y
			)
		end
	end))
end

-- LEWY SIDEBAR (zakladki)
local tabBar = new("Frame", {
	Size = UDim2.new(0, 210, 1, -160),
	Position = UDim2.fromOffset(0, 96),
	BackgroundColor3 = Theme.sidebar,
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
}, main)
new("UIListLayout", {
	SortOrder = Enum.SortOrder.LayoutOrder,
	Padding = UDim.new(0, 2),
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
}, tabBar)
new("UIPadding", { PaddingTop = UDim.new(0, 8) }, tabBar)

-- SRODKOWY CONTENT
local pages = new("Frame", {
	Size = UDim2.new(1, -(226 + 16), 1, -96),
	Position = UDim2.fromOffset(226, 88),
	BackgroundTransparency = 1,
}, main)

-- PRAWA STRONA - podglad postaci (calosc w do-end -> mniej local registers)
do
	local previewPanel = new("Frame", {
		Size = UDim2.new(0, 210, 1, -40),
		Position = UDim2.new(1, -210, 0, 40),
		BackgroundColor3 = Theme.sidebar,
		BorderSizePixel = 0,
		Visible = false,
	}, main)

	new("TextLabel", {
		Size = UDim2.new(1, -16, 0, 22),
		Position = UDim2.fromOffset(8, 8),
		BackgroundTransparency = 1,
		Text = "PODGLAD POSTACI",
		TextColor3 = Theme.dim,
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, previewPanel)

	local previewViewport = new("ViewportFrame", {
		Size = UDim2.new(1, -16, 0, 280),
		Position = UDim2.fromOffset(8, 34),
		BackgroundColor3 = Color3.fromRGB(8, 8, 9),
		BorderSizePixel = 0,
	}, previewPanel)
	pcall(function()
		previewViewport.Ambient = Color3.fromRGB(180, 180, 200)
		previewViewport.LightColor = Color3.fromRGB(255, 255, 255)
		previewViewport.LightDirection = Vector3.new(-1, -1, -1)
	end)
	new("UICorner", { CornerRadius = UDim.new(0, 8) }, previewViewport)
	stroke(previewViewport, Theme.line, 1)

	local previewWorld = Instance.new("WorldModel")
	previewWorld.Parent = previewViewport
	local previewCam = Instance.new("Camera")
	previewCam.Parent = previewViewport
	previewViewport.CurrentCamera = previewCam
	previewCam.CFrame = CFrame.new(0, 2, 5.5) * CFrame.Angles(math.rad(-8), 0, 0)

	local previewInfo = new("TextLabel", {
		Size = UDim2.new(1, -16, 0, 60),
		Position = UDim2.fromOffset(8, 322),
		BackgroundTransparency = 1,
		Text = "Ladowanie postaci...",
		TextColor3 = Theme.dim,
		Font = Enum.Font.Gotham,
		TextSize = 11,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
	}, previewPanel)

	local previewModel, previewHl
	local previewBusy = false

	local function cleanClone(model)
		for _, d in ipairs(model:GetDescendants()) do
			if d:IsA("BaseScript") or d:IsA("LocalScript") or d:IsA("Script")
				or d:IsA("Sound") or d:IsA("BillboardGui") or d:IsA("Highlight")
				or d:IsA("ForceField") or d:IsA("ParticleEmitter")
				or d:IsA("Fire") or d:IsA("Smoke") or d:IsA("Sparkles") then
				d:Destroy()
			elseif d:IsA("BasePart") then
				d.Anchored = true
				d.CanCollide = false
				d.AssemblyLinearVelocity = Vector3.zero
				d.AssemblyAngularVelocity = Vector3.zero
			end
		end
		local hum = model:FindFirstChildOfClass("Humanoid")
		if hum then
			hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			pcall(function()
				hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
				hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
				hum.PlatformStand = true
			end)
		end
	end

	local function frameCamera(model)
		local ok, cf, size = pcall(function()
			return model:GetBoundingBox()
		end)
		if ok and cf and size then
			local dist = math.max(size.X, size.Y, size.Z) * 1.15 + 1.2
			local lookAt = cf.Position
			previewCam.CFrame = CFrame.new(lookAt + Vector3.new(0, size.Y * 0.1, dist), lookAt)
		else
			local root = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
			if root then
				local p = root.Position
				previewCam.CFrame = CFrame.new(p + Vector3.new(0, 1.2, 5), p + Vector3.new(0, 0.8, 0))
			end
		end
	end

	local function buildFromCharacter(char)
		local wasArchivable = char.Archivable
		char.Archivable = true
		local ok, clone = pcall(function()
			return char:Clone()
		end)
		char.Archivable = wasArchivable
		if not ok or not clone then
			return nil
		end
		cleanClone(clone)
		return clone
	end

	local function buildFromUserId()
		local ok, model = pcall(function()
			return Players:CreateHumanoidModelFromUserIdAsync(player.UserId)
		end)
		if ok and model then
			cleanClone(model)
			return model
		end
		return nil
	end

	local function refreshPreviewCharacter()
		if previewBusy then return end
		previewBusy = true
		task.spawn(function()
			if previewModel then
				previewModel:Destroy()
				previewModel = nil
			end
			if previewHl then
				previewHl:Destroy()
				previewHl = nil
			end

			local clone = nil
			local char = player.Character
			if char and char:FindFirstChild("HumanoidRootPart") then
				clone = buildFromCharacter(char)
			end
			if not clone then
				clone = buildFromUserId()
			end
			if not clone then
				previewInfo.Text = "Nie udalo sie zaladowac postaci"
				previewBusy = false
				return
			end

			clone.Parent = previewWorld
			previewModel = clone

			pcall(function()
				clone:PivotTo(CFrame.new(0, 0, 0))
			end)
			frameCamera(clone)

			previewHl = Instance.new("Highlight")
			previewHl.Adornee = clone
			previewHl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
			previewHl.FillTransparency = 0.45
			previewHl.OutlineTransparency = 0
			previewHl.FillColor = accent
			previewHl.OutlineColor = accent
			previewHl.Parent = previewViewport

			previewInfo.Text = "Podglad gotowy\n(ESP / Chams z Visuals)"
			previewBusy = false
		end)
	end

	track(player.CharacterAdded:Connect(function()
		task.delay(0.6, refreshPreviewCharacter)
	end))
	task.delay(0.3, refreshPreviewCharacter)
	task.delay(2, refreshPreviewCharacter)

	function X.updatePreviewVisuals()
		if previewHl and previewHl.Parent then
			local c = accent
			if Flags.espColor == "Rainbow" then
				c = Color3.fromHSV((os.clock() * 0.25) % 1, 0.9, 1)
			elseif Flags.espColor == "Custom" then
				c = Color3.fromHSV((Flags.espHue or 280) / 360, 1, 1)
			elseif Flags.espColor == "Red" then c = Color3.fromRGB(255, 60, 60)
			elseif Flags.espColor == "Green" then c = Color3.fromRGB(60, 255, 100)
			elseif Flags.espColor == "Cyan" then c = Color3.fromRGB(0, 230, 255)
			elseif Flags.espColor == "Yellow" then c = Color3.fromRGB(255, 255, 0)
			elseif Flags.espColor == "Purple" then c = Color3.fromRGB(170, 0, 255)
			elseif Flags.espColor == "White" then c = Color3.fromRGB(255, 255, 255)
			end
			local fillT = Flags.chamsTrans or 0.5
			if Flags.chamsPulse then
				fillT = math.clamp(fillT + math.sin(os.clock() * 3) * 0.2, 0, 1)
			end
			local style = Flags.chamsStyle or "Fill + outline"
			previewHl.FillColor = c
			previewHl.OutlineColor = c
			previewHl.FillTransparency = (style == "Outline only") and 1 or fillT
			previewHl.OutlineTransparency = (style == "Fill only") and 1 or 0
			previewHl.Enabled = true
		end
		if previewInfo then
			local lines = {}
			if Flags.espOn then table.insert(lines, "ESP ON") end
			if Flags.espChams then table.insert(lines, "Chams: " .. tostring(Flags.chamsStyle or "-")) end
			if Flags.espBox then table.insert(lines, "Box: " .. tostring(Flags.espBoxStyle or "Full")) end
			if Flags.espHealth then table.insert(lines, "Health bar") end
			if #lines > 0 then
				previewInfo.Text = table.concat(lines, "\n")
			elseif previewModel then
				previewInfo.Text = "Podglad gotowy\n(ESP / Chams z Visuals)"
			end
		end
	end
end

--========================================================
-- ZAKŁADKI / SEKTORY
--========================================================
local tabs = {}
local selectedTab

local function refreshTabs()
	for _, t in ipairs(tabs) do
		local sel = (t == selectedTab)
		t.page.Visible = sel
		t.btn.TextColor3 = sel and Color3.new(1, 1, 1) or Color3.fromRGB(122, 122, 130)
		t.btn.BackgroundColor3 = Theme.selected
		t.btn.BackgroundTransparency = 1
		if t.indicator then
			t.indicator.BackgroundTransparency = 1
		end
		if t.icon then
			t.icon.set(t.btn.TextColor3)
		end
		if sel and X.crumb and t.label then
			X.crumb.Text = t.label
			if X.crumbIcon then
				X.crumbIcon:ClearAllChildren()
				X.icon(t.kind, X.crumbIcon, 14).set(Color3.fromRGB(235, 235, 235))
			end
		end
	end
end
onAccent(refreshTabs)

local SectionMethods = {}
SectionMethods.__index = SectionMethods

local function addTab(name)
	local tabIcon, tabLabel = name:match("^(%S+)%s+(.+)$")
	tabLabel = tabLabel or name
	local btn = new("TextButton", {
		Size = UDim2.new(1, -28, 0, 38),
		BackgroundColor3 = Theme.selected,
		BackgroundTransparency = 1,
		Text = tabLabel,
		TextColor3 = Theme.dim,
		Font = Enum.Font.GothamBold,
		TextSize = 15,
		TextXAlignment = Enum.TextXAlignment.Left,
		AutoButtonColor = false,
		LayoutOrder = #tabs + 1,
	}, tabBar)
	new("UICorner", { CornerRadius = UDim.new(0, 6) }, btn)
	new("UIPadding", { PaddingLeft = UDim.new(0, 44) }, btn)
	local iconLbl = X.icon(tabIcon, btn, 20)
	iconLbl.root.Position = UDim2.new(0, -34, 0.5, -10)

	local indicator = new("Frame", {
		Size = UDim2.new(0, 3, 0.55, 0),
		Position = UDim2.new(0, 0, 0.225, 0),
		BackgroundColor3 = accent,
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
	}, btn)
	reg(indicator, "BackgroundColor3")
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, indicator)

	local page = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
	}, pages)

	local function column(xScale, xOffset)
		local col = new("ScrollingFrame", {
			Position = UDim2.new(xScale, xOffset, 0, 6),
			Size = UDim2.new(0.5, -10, 1, -12),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = Theme.line,
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollingDirection = Enum.ScrollingDirection.Y,
		}, page)
		new("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder }, col)
		new("UIPadding", { PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4) }, col)
		return col
	end

	local tab = {
		btn = btn,
		icon = iconLbl,
		kind = tabIcon,
		label = tabLabel,
		name = name,
		page = page,
		left = column(0, 6),
		right = column(0.5, 2),
		count = 0,
		sections = {},
		indicator = indicator,
	}
	table.insert(tabs, tab)

	btn.MouseButton1Click:Connect(function()
		selectedTab = tab
		refreshTabs()
		playUi()
	end)

	if not selectedTab then
		selectedTab = tab
		refreshTabs()
	end

	function tab:Section(side, title)
		local parent = (side == "left") and self.left or self.right
		self.count = self.count + 1

		local frame = new("Frame", {
			Size = UDim2.new(1, -4, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			LayoutOrder = self.count,
		}, parent)
		new("UIPadding", {
			PaddingTop = UDim.new(0, 5), PaddingBottom = UDim.new(0, 6),
			PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6),
		}, frame)
		new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, frame)

		local sec = setmetatable({ frame = frame, n = 0, entries = {}, tab = self, title = title, collapsed = false }, SectionMethods)

		local header = new("TextButton", {
			Size = UDim2.new(1, 0, 0, 24),
			BackgroundTransparency = 1,
			Text = title,
			Visible = (title ~= ""),
			Font = Enum.Font.GothamBold,
			TextSize = 16,
			TextXAlignment = Enum.TextXAlignment.Left,
			AutoButtonColor = false,
			LayoutOrder = 0,
			TextColor3 = Color3.fromRGB(112, 112, 118),
		}, frame)
		sec.header = header
		header.MouseButton1Click:Connect(function()
			sec.collapsed = not sec.collapsed
			applySearch(currentQuery)
		end)

		table.insert(self.sections, sec)
		return sec
	end

	return tab
end

local function nextOrder(self)
	self.n = self.n + 1
	return self.n
end

-- rejestr opcji (wyszukiwarka + zwijanie sekcji)
local allEntries = {}
local function register(sec, name, row, searchable)
	local e = {
		name = name:lower(), row = row, sec = sec, tab = sec.tab,
		searchable = (searchable ~= false), match = true,
	}
	table.insert(allEntries, e)
	table.insert(sec.entries, e)
end

function applySearch(q)
	q = (q or ""):lower()
	currentQuery = q
	local counts = {}

	for _, e in ipairs(allEntries) do
		if e.searchable then
			e.match = (q == "") or (e.name:find(q, 1, true) ~= nil)
			if e.match then
				counts[e.tab] = (counts[e.tab] or 0) + 1
			end
		end
	end

	for _, t in ipairs(tabs) do
		for _, sec in ipairs(t.sections) do
			local any = (q == "")
			local hasSearchable = false
			for _, e in ipairs(sec.entries) do
				if e.searchable then
					hasSearchable = true
					if e.match then
						any = true
					end
				end
			end

			local secVisible = any or not hasSearchable
			sec.frame.Visible = secVisible
			local collapsed = sec.collapsed and q == ""

			for _, e in ipairs(sec.entries) do
				local show
				if e.searchable then
					show = e.match
				else
					show = secVisible
				end
				e.row.Visible = show and not collapsed
			end

			if sec.header then
				sec.header.Text = sec.title
				sec.header.TextTransparency = sec.collapsed and 0.5 or 0
			end
		end
		t.btn.TextTransparency = (q ~= "" and not counts[t]) and 0.6 or 0
	end

	if q ~= "" and not counts[selectedTab] then
		for _, t in ipairs(tabs) do
			if counts[t] then
				selectedTab = t
				break
			end
		end
		refreshTabs()
	end
end

--========================================================
-- ELEMENTY: Toggle / Slider / Dropdown / Keybind / Button / TextBox / Label / PlayerList
--========================================================
function SectionMethods:Toggle(name, flag, default, cb)
	local row = new("TextButton", {
		Size = UDim2.new(1, 0, 0, 22),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		LayoutOrder = nextOrder(self),
	}, self.frame)

	local nameLbl = new("TextLabel", {
		Size = UDim2.new(1, -36, 1, 0),
		Position = UDim2.fromOffset(36, 0),
		BackgroundTransparency = 1,
		Text = name,
		TextColor3 = Theme.text,
		Font = Enum.Font.GothamMedium,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, row)

	local sw = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.fromOffset(28, 14),
		BackgroundColor3 = Theme.off,
		BorderSizePixel = 0,
	}, row)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, sw)

	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 2, 0.5, 0),
		Size = UDim2.fromOffset(10, 10),
		BackgroundColor3 = Color3.fromRGB(80, 80, 86),
		BorderSizePixel = 0,
	}, sw)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, knob)

	register(self, name, row)

	local first = true
	local function paint()
		local on = Flags[flag]
		nameLbl.TextColor3 = on and Theme.text or Color3.fromRGB(125, 125, 130)
		local info = TweenInfo.new(first and 0 or 0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		TweenService:Create(sw, info, { BackgroundColor3 = on and accent or Theme.off }):Play()
		TweenService:Create(knob, info, {
			Position = on and UDim2.new(1, -12, 0.5, 0) or UDim2.new(0, 2, 0.5, 0),
			BackgroundColor3 = on and Color3.new(1, 1, 1) or Color3.fromRGB(80, 80, 86),
		}):Play()
	end

	local function set(v)
		Flags[flag] = v and true or false
		paint()
		if cb then
			cb(Flags[flag])
		end
	end
	Setters[flag] = set
	Defaults[flag] = default and true or false
	set(default)
	first = false
	onAccent(paint)

	row.MouseButton1Click:Connect(function()
		playUi()
		set(not Flags[flag])
	end)
end

function SectionMethods:Slider(name, flag, min, max, default, step, suffix, cb)
	step = step or 1
	suffix = suffix or ""

	local row = new("Frame", {
		Size = UDim2.new(1, 0, 0, 26),
		BackgroundTransparency = 1,
		LayoutOrder = nextOrder(self),
	}, self.frame)

	new("TextLabel", {
		Size = UDim2.new(0.6, 0, 0, 14),
		BackgroundTransparency = 1,
		Text = name,
		TextColor3 = Theme.text,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, row)

	local valueLabel = new("TextLabel", {
		Size = UDim2.new(0.4, 0, 0, 14),
		Position = UDim2.fromScale(0.6, 0),
		BackgroundTransparency = 1,
		TextColor3 = Theme.dim,
		Font = Enum.Font.Gotham,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, row)

	register(self, name, row)

	local bar = new("Frame", {
		Size = UDim2.new(1, 0, 0, 3),
		Position = UDim2.fromOffset(0, 18),
		BackgroundColor3 = Theme.off,
		BorderSizePixel = 0,
	}, row)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, bar)

	local fill = new("Frame", { Size = UDim2.fromScale(0, 1), BorderSizePixel = 0, BackgroundColor3 = Color3.new(1, 1, 1) }, bar)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, fill)
	Theme.accentGradient(fill, 0)

	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.fromOffset(3, 10),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = 2,
	}, bar)
	new("UICorner", { CornerRadius = UDim.new(0, 2) }, knob)
	local ks = new("UIStroke", { Thickness = 0, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, knob)
	reg(ks, "Color")

	local hit = new("TextButton", {
		Size = UDim2.new(1, 0, 0, 18),
		Position = UDim2.fromOffset(0, 17),
		BackgroundTransparency = 1,
		Text = "",
	}, row)

	local function set(v)
		v = tonumber(v) or default
		v = math.clamp(v, min, max)
		v = round3(math.floor(v / step + 0.5) * step)
		v = math.clamp(v, min, max)
		Flags[flag] = v
		local frac = (v - min) / (max - min)
		fill.Size = UDim2.new(frac, 0, 1, 0)
		knob.Position = UDim2.new(frac, 0, 0.5, 0)
		valueLabel.Text = tostring(v) .. suffix
		if cb then
			cb(v)
		end
	end
	Setters[flag] = set
	Defaults[flag] = default
	set(default)

	local dragging = false
	local function fromX(x)
		local rel = math.clamp((x - bar.AbsolutePosition.X) / math.max(bar.AbsoluteSize.X, 1), 0, 1)
		set(min + (max - min) * rel)
	end

	hit.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			fromX(input.Position.X)
		end
	end)
	track(UIS.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch) then
			fromX(input.Position.X)
		end
	end))
	track(UIS.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end))
end

function SectionMethods:Dropdown(name, flag, options, default, cb)
	local row = new("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = nextOrder(self),
	}, self.frame)
	new("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, row)

	new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 14),
		BackgroundTransparency = 1,
		Text = name,
		TextColor3 = Theme.text,
		Font = Enum.Font.Gotham,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 1,
		Visible = false,
	}, row)

	local btn = new("TextButton", {
		Size = UDim2.new(1, 0, 0, 27),
		BackgroundColor3 = Theme.off,
		BorderSizePixel = 0,
		TextColor3 = Theme.text,
		Font = Enum.Font.Gotham,
		TextSize = 12,
		AutoButtonColor = false,
		LayoutOrder = 2,
	}, row)
	stroke(btn)
	btn.TextXAlignment = Enum.TextXAlignment.Left
	btn.TextSize = 13
	new("UIPadding", { PaddingLeft = UDim.new(0, 12) }, btn)
	do
		local ch = X.icon("chevron", btn, 16)
		ch.root.AnchorPoint = Vector2.new(1, 0.5)
		ch.root.Position = UDim2.new(1, -12, 0.5, 0)
		ch.set(Theme.dim)
	end
	hover(btn, Theme.off, Theme.hover)

	register(self, name, row)

	local list = new("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Visible = false,
		LayoutOrder = 3,
	}, row)
	new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, list)

	local function set(v)
		if not table.find(options, v) then
			v = default
		end
		Flags[flag] = v
		btn.Text = name .. ": " .. tostring(v)
		list.Visible = false
		if cb then
			cb(v)
		end
	end
	Setters[flag] = set
	Defaults[flag] = default
	FlagOptions[flag] = options
	set(default)

	for i, opt in ipairs(options) do
		local o = new("TextButton", {
			Size = UDim2.new(1, 0, 0, 26),
			BackgroundColor3 = Theme.bg,
			BorderSizePixel = 0,
			Text = opt,
			TextColor3 = Theme.dim,
			Font = Enum.Font.Gotham,
			TextSize = 12,
			AutoButtonColor = false,
			LayoutOrder = i,
		}, list)
		new("UICorner", { CornerRadius = UDim.new(0, 6) }, o)
		hover(o, Theme.bg, Theme.off)
		o.MouseButton1Click:Connect(function()
			set(opt)
		end)
	end

	btn.MouseButton1Click:Connect(function()
		list.Visible = not list.Visible
	end)
end

function SectionMethods:Keybind(name, flag, default)
	local row = new("Frame", {
		Size = UDim2.new(1, 0, 0, 26),
		BackgroundTransparency = 1,
		LayoutOrder = nextOrder(self),
	}, self.frame)

	local keyLbl = new("TextLabel", {
		Size = UDim2.new(0.55, -6, 1, 0),
		BackgroundColor3 = Theme.off,
		BorderSizePixel = 0,
		Text = name,
		TextColor3 = Theme.text,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, row)
	stroke(keyLbl)
	new("UIPadding", { PaddingLeft = UDim.new(0, 12) }, keyLbl)

	local btn = new("TextButton", {
		Size = UDim2.new(0.45, 0, 1, 0),
		Position = UDim2.fromScale(0.55, 0),
		BackgroundColor3 = Theme.off,
		BorderSizePixel = 0,
		TextColor3 = Theme.dim,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
		AutoButtonColor = false,
	}, row)
	stroke(btn)
	new("UIPadding", { PaddingLeft = UDim.new(0, 12) }, btn)

	register(self, name, row)

	local function set(v)
		Flags[flag] = (type(v) == "string") and v or "None"
		btn.Text = "Key: " .. Flags[flag]
	end
	Setters[flag] = set
	Defaults[flag] = default
	set(default)

	btn.MouseButton1Click:Connect(function()
		btn.Text = "Key: ..."
		capturing = true
		local conn
		conn = UIS.InputBegan:Connect(function(input)
			local t = input.UserInputType
			if t == Enum.UserInputType.Keyboard then
				if input.KeyCode == Enum.KeyCode.Escape then
					set("None")
				else
					set(input.KeyCode.Name)
				end
				capturing = false
				conn:Disconnect()
			elseif t == Enum.UserInputType.MouseButton1
				or t == Enum.UserInputType.MouseButton2
				or t == Enum.UserInputType.MouseButton3 then
				set(t.Name)
				capturing = false
				conn:Disconnect()
			end
		end)
	end)
end

function SectionMethods:Button(name, cb)
	local btn = new("TextButton", {
		Size = UDim2.new(1, 0, 0, 26),
		BackgroundColor3 = Theme.off,
		BorderSizePixel = 0,
		Text = name,
		TextColor3 = Theme.text,
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		AutoButtonColor = false,
		LayoutOrder = nextOrder(self),
	}, self.frame)
	stroke(btn)
	hover(btn, Theme.off, Theme.hover)
	register(self, name, btn)
	btn.MouseButton1Click:Connect(function()
		playUi()
		cb()
	end)
	return btn
end

function SectionMethods:TextBox(placeholder, default)
	local box = new("TextBox", {
		Size = UDim2.new(1, 0, 0, 26),
		BackgroundColor3 = Theme.off,
		BorderSizePixel = 0,
		Text = default or "",
		PlaceholderText = placeholder,
		PlaceholderColor3 = Theme.dim,
		TextColor3 = Theme.text,
		Font = Enum.Font.Gotham,
		TextSize = 12,
		ClearTextOnFocus = false,
		LayoutOrder = nextOrder(self),
	}, self.frame)
	stroke(box)
	new("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, box)
	register(self, "", box, false)
	return box
end

function SectionMethods:Label(text)
	local lbl = new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Text = text,
		TextColor3 = Theme.dim,
		Font = Enum.Font.Gotham,
		TextSize = 12,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = nextOrder(self),
	}, self.frame)
	register(self, "", lbl, false)
	return lbl
end

function SectionMethods:Swatches(name, hues, cb)
	local row = new("Frame", {
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundTransparency = 1,
		LayoutOrder = nextOrder(self),
	}, self.frame)

	new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 14),
		BackgroundTransparency = 1,
		Text = name,
		TextColor3 = Theme.text,
		Font = Enum.Font.Gotham,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, row)

	local holder = new("Frame", {
		Size = UDim2.new(1, 0, 0, 20),
		Position = UDim2.fromOffset(0, 18),
		BackgroundTransparency = 1,
	}, row)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, holder)

	for i, h in ipairs(hues) do
		local b = new("TextButton", {
			Size = UDim2.fromOffset(24, 20),
			BackgroundColor3 = Color3.fromHSV(h / 360, 0.6, 1),
			BorderSizePixel = 0,
			Text = "",
			AutoButtonColor = false,
			LayoutOrder = i,
		}, holder)
		stroke(b)
		b.MouseButton1Click:Connect(function()
			playUi()
			cb(h)
		end)
	end

	register(self, name, row)
end

function SectionMethods:TextArea(placeholder, height)
	local box = new("TextBox", {
		Size = UDim2.new(1, 0, 0, height),
		BackgroundColor3 = Theme.off,
		BorderSizePixel = 0,
		Text = "",
		PlaceholderText = placeholder,
		PlaceholderColor3 = Theme.dim,
		TextColor3 = Theme.text,
		Font = Enum.Font.Gotham,
		TextSize = 11,
		ClearTextOnFocus = false,
		MultiLine = true,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		LayoutOrder = nextOrder(self),
	}, self.frame)
	stroke(box)
	new("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, box)
	register(self, "", box, false)
	return box
end

function SectionMethods:PlayerList(height, onSelect)
	local list = new("ScrollingFrame", {
		Size = UDim2.new(1, 0, 0, height),
		BackgroundColor3 = Theme.off,
		BorderSizePixel = 0,
		ScrollBarThickness = 2,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		LayoutOrder = nextOrder(self),
	}, self.frame)
	stroke(list)
	new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.Name }, list)
	register(self, "", list, false)

	local selected = nil
	local buttons = {}

	local function refresh()
		for _, b in ipairs(buttons) do
			b:Destroy()
		end
		buttons = {}
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= player then
				local b = new("TextButton", {
					Name = plr.Name,
					Size = UDim2.new(1, -4, 0, 20),
					BackgroundColor3 = Theme.bg,
					BorderSizePixel = 0,
					Text = plr.Name,
					TextColor3 = (selected == plr) and accent or Theme.dim,
					Font = Enum.Font.Gotham,
					TextSize = 12,
					AutoButtonColor = false,
				}, list)
				b.MouseButton1Click:Connect(function()
					selected = plr
					if onSelect then
						onSelect(plr)
					end
					refresh()
				end)
				table.insert(buttons, b)
			end
		end
	end

	track(Players.PlayerAdded:Connect(function()
		refresh()
	end))
	track(Players.PlayerRemoving:Connect(function(p)
		if selected == p then
			selected = nil
			if onSelect then
				onSelect(nil)
			end
		end
		task.defer(refresh)
	end))
	refresh()

	return {
		get = function()
			return selected
		end,
		refresh = refresh,
	}
end

--========================================================
-- POWIADOMIENIA (toasty z animacja i paskiem postepu)
--========================================================
local notify
do
	local holder = new("Frame", {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -16, 1, -16),
		Size = UDim2.fromOffset(280, 300),
		BackgroundTransparency = 1,
	}, gui)
	new("UIListLayout", {
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Bottom,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
	}, holder)

	local n = 0
	notify = function(text, duration)
		duration = duration or 2.5
		n = n + 1

		local card = new("Frame", {
			Size = UDim2.fromOffset(260, 38),
			BackgroundColor3 = Theme.panel,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			LayoutOrder = n,
			ClipsDescendants = true,
		}, holder)
		new("UICorner", { CornerRadius = UDim.new(0, 10) }, card)
		local st = new("UIStroke", { Color = accent, Thickness = 1.2, Transparency = 1 }, card)

		local pill = new("Frame", {
			Size = UDim2.new(0, 3, 1, -14),
			Position = UDim2.fromOffset(9, 7),
			BorderSizePixel = 0,
			BackgroundColor3 = accent,
			BackgroundTransparency = 1,
		}, card)
		new("UICorner", { CornerRadius = UDim.new(1, 0) }, pill)

		local lbl = new("TextLabel", {
			Position = UDim2.fromOffset(22, 0),
			Size = UDim2.new(1, -30, 1, -3),
			BackgroundTransparency = 1,
			Text = text,
			TextColor3 = Theme.text,
			Font = Enum.Font.GothamMedium,
			TextSize = 13,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTransparency = 1,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, card)

		local prog = new("Frame", {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, 2),
			BorderSizePixel = 0,
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 1,
		}, card)
		new("UIGradient", { Color = ColorSequence.new(accent, Theme.a2) }, prog)

		local tin = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		TweenService:Create(card, tin, { BackgroundTransparency = 0.06 }):Play()
		TweenService:Create(st, tin, { Transparency = 0.2 }):Play()
		TweenService:Create(pill, tin, { BackgroundTransparency = 0 }):Play()
		TweenService:Create(lbl, tin, { TextTransparency = 0 }):Play()
		TweenService:Create(prog, tin, { BackgroundTransparency = 0 }):Play()
		TweenService:Create(prog, TweenInfo.new(duration, Enum.EasingStyle.Linear), { Size = UDim2.new(0, 0, 0, 2) }):Play()

		task.delay(duration, function()
			if not card.Parent then
				return
			end
			local tout = TweenInfo.new(0.3)
			TweenService:Create(card, tout, { BackgroundTransparency = 1 }):Play()
			TweenService:Create(st, tout, { Transparency = 1 }):Play()
			TweenService:Create(pill, tout, { BackgroundTransparency = 1 }):Play()
			TweenService:Create(lbl, tout, { TextTransparency = 1 }):Play()
			TweenService:Create(prog, tout, { BackgroundTransparency = 1 }):Play()
			task.delay(0.35, function()
				card:Destroy()
			end)
		end)
	end
end

--========================================================
-- FUNKCJE POMOCNICZE
--========================================================
local function matchesBind(input, bind)
	if not bind or bind == "None" then
		return false
	end
	if input.UserInputType.Name == bind then
		return true
	end
	return input.KeyCode ~= Enum.KeyCode.Unknown and input.KeyCode.Name == bind
end

local function isBindDown(bind)
	if not bind or bind == "None" then
		return false
	end
	if bind:sub(1, 5) == "Mouse" then
		return UIS:IsMouseButtonPressed(Enum.UserInputType[bind])
	end
	local key = Enum.KeyCode[bind]
	return key ~= nil and UIS:IsKeyDown(key)
end

local function isEnemy(plr, useTeamCheck)
	if not useTeamCheck then
		return true
	end
	return player.Neutral or plr.Team ~= player.Team
end

local function getHumanoid(char)
	return char and char:FindFirstChildOfClass("Humanoid")
end

local function getRoot(char)
	return char and char:FindFirstChild("HumanoidRootPart")
end

-- Zapamiętuje oryginalną wartość właściwości i przywraca ją po wyłączeniu funkcji
local originals = {}
local function setProp(obj, key, prop, on, value)
	local rec = originals[key]
	if on then
		if not rec or rec.obj ~= obj then
			rec = { obj = obj, val = obj[prop] }
			originals[key] = rec
		end
		obj[prop] = value
	elseif rec then
		if rec.obj == obj and obj.Parent then
			obj[prop] = rec.val
		end
		originals[key] = nil
	end
end

-- Rysowanie linii na ekranie (ramki obrócone)
local function getLine(pool, i)
	local l = pool[i]
	if not l then
		l = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			BorderSizePixel = 0,
			Visible = false,
		}, lineFolder)
		pool[i] = l
	end
	return l
end

local function setLine(l, a, b, color, thickness)
	local d = b - a
	l.Visible = true
	l.BackgroundColor3 = color
	l.Size = UDim2.fromOffset(d.Magnitude, thickness)
	l.Position = UDim2.fromOffset((a.X + b.X) / 2, (a.Y + b.Y) / 2)
	l.Rotation = math.deg(math.atan2(d.Y, d.X))
end

local function project(cam, part)
	local p = cam:WorldToViewportPoint(part.Position)
	return Vector2.new(p.X, p.Y), p.Z > 0
end

local function projectPos(cam, pos)
	local p = cam:WorldToViewportPoint(pos)
	return Vector2.new(p.X, p.Y), p.Z > 0
end

local function rot2(v, a)
	local c, s = math.cos(a), math.sin(a)
	return Vector2.new(v.X * c - v.Y * s, v.X * s + v.Y * c)
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

local function isVisible(part, char)
	local cam = workspace.CurrentCamera
	local origin = cam.CFrame.Position
	rayParams.FilterDescendantsInstances = { player.Character, cam }
	local res = workspace:Raycast(origin, part.Position - origin, rayParams)
	return res == nil or res.Instance:IsDescendantOf(char)
end

--========================================================
-- ESP
--========================================================
local ESPColors = {
	White = Color3.fromRGB(255, 255, 255),
	Red = Color3.fromRGB(255, 60, 60),
	Green = Color3.fromRGB(60, 255, 100),
	Purple = Color3.fromRGB(170, 0, 255),
	Yellow = Color3.fromRGB(255, 255, 0),
	Cyan = Color3.fromRGB(0, 230, 255),
}

local function espColorFor(plr)
	if ignored[plr] then
		return Color3.fromRGB(80, 255, 120)
	end
	if Flags.espVisColors then
		local char = plr.Character
		local head = char and char:FindFirstChild("Head")
		local vis = head and isVisible(head, char)
		return Color3.fromHSV((vis and Flags.espHueVis or Flags.espHueHid) / 360, 1, 1)
	end
	local mode = Flags.espColor
	if mode == "Accent" then
		return accent
	elseif mode == "Team" then
		return plr.TeamColor.Color
	elseif mode == "Rainbow" then
		return Color3.fromHSV((os.clock() * 0.25) % 1, 0.9, 1)
	elseif mode == "Custom" then
		return Color3.fromHSV(Flags.espHue / 360, 1, 1)
	end
	return ESPColors[mode] or ESPColors.White
end

local R15Joints = {
	{ "Head", "UpperTorso" }, { "UpperTorso", "LowerTorso" },
	{ "UpperTorso", "LeftUpperArm" }, { "LeftUpperArm", "LeftLowerArm" }, { "LeftLowerArm", "LeftHand" },
	{ "UpperTorso", "RightUpperArm" }, { "RightUpperArm", "RightLowerArm" }, { "RightLowerArm", "RightHand" },
	{ "LowerTorso", "LeftUpperLeg" }, { "LeftUpperLeg", "LeftLowerLeg" }, { "LeftLowerLeg", "LeftFoot" },
	{ "LowerTorso", "RightUpperLeg" }, { "RightUpperLeg", "RightLowerLeg" }, { "RightLowerLeg", "RightFoot" },
}
local R6Joints = {
	{ "Head", "Torso" }, { "Torso", "Left Arm" }, { "Torso", "Right Arm" },
	{ "Torso", "Left Leg" }, { "Torso", "Right Leg" },
}

local espCache = {}

local function hideLines(d)
	for _, l in ipairs(d.lines) do
		l.Visible = false
	end
end

local function clearESP(plr)
	local d = espCache[plr]
	if d then
		d.hl:Destroy()
		d.bb:Destroy()
		d.nameBB:Destroy()
		d.infoBB:Destroy()
		if d.dotBB then
			d.dotBB:Destroy()
		end
		for _, l in ipairs(d.lines) do
			l:Destroy()
		end
		espCache[plr] = nil
	end
end

local function clearAllESP()
	for plr in pairs(espCache) do
		clearESP(plr)
	end
end

local function buildESP(plr)
	clearESP(plr)
	local char = plr.Character
	local root = getRoot(char)
	if not (char and root and getHumanoid(char)) then
		return
	end

	local hl = new("Highlight", {
		Adornee = char,
		DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
		FillTransparency = 0.5,
		OutlineTransparency = 0,
	}, espFolder)

	local bb = new("BillboardGui", {
		Adornee = root,
		Size = UDim2.fromScale(4.5, 6),
		AlwaysOnTop = true,
		LightInfluence = 0,
		ResetOnSpawn = false,
	}, espFolder)

	local box = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, bb)
	local boxStroke = new("UIStroke", { Thickness = 1.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, box)

	local corners = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false }, box)
	local cornerFrames = {}
	local cdefs = {
		{ 0, 0, true }, { 0, 0, false }, { 1, 0, true }, { 1, 0, false },
		{ 0, 1, true }, { 0, 1, false }, { 1, 1, true }, { 1, 1, false },
	}
	for i, c in ipairs(cdefs) do
		cornerFrames[i] = new("Frame", {
			AnchorPoint = Vector2.new(c[1], c[2]),
			Position = UDim2.fromScale(c[1], c[2]),
			Size = c[3] and UDim2.new(0.28, 0, 0, 2) or UDim2.new(0, 2, 0.2, 0),
			BorderSizePixel = 0,
		}, corners)
	end

	local hpBack = new("Frame", {
		Size = UDim2.new(0, 5, 1, 0),
		Position = UDim2.new(0, -9, 0, 0),
		BackgroundColor3 = Color3.fromRGB(12, 12, 14),
		BorderSizePixel = 0,
	}, bb)
	new("UIStroke", {
		Color = Color3.fromRGB(0, 0, 0),
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, hpBack)
	local hpFill = new("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(1, 1),
		BorderSizePixel = 0,
		BackgroundColor3 = Color3.fromRGB(60, 255, 100),
	}, hpBack)
	new("Frame", {
		Size = UDim2.new(1, 0, 0, 1),
		Position = UDim2.fromOffset(0, 0),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 0.65,
		BorderSizePixel = 0,
	}, hpFill)

	local nameBB = new("BillboardGui", {
		Adornee = char:FindFirstChild("Head") or root,
		Size = UDim2.fromOffset(240, 22),
		StudsOffset = Vector3.new(0, 2.55, 0),
		AlwaysOnTop = true,
		LightInfluence = 0,
		ResetOnSpawn = false,
	}, espFolder)

	local nameLabel = new("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		TextStrokeTransparency = 0.25,
		TextStrokeColor3 = Color3.new(0, 0, 0),
	}, nameBB)

	local infoBB = new("BillboardGui", {
		Adornee = root,
		Size = UDim2.fromOffset(220, 34),
		StudsOffset = Vector3.new(0, -3.6, 0),
		AlwaysOnTop = true,
		LightInfluence = 0,
		ResetOnSpawn = false,
	}, espFolder)

	local distLabel = new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 16),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		TextSize = 13,
		TextStrokeTransparency = 0.3,
	}, infoBB)

	local toolLabel = new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 16),
		Position = UDim2.fromOffset(0, 16),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		TextSize = 13,
		TextStrokeTransparency = 0.3,
	}, infoBB)

	local head = char:FindFirstChild("Head")
	local dotBB, dot
	if head then
		dotBB = new("BillboardGui", {
			Adornee = head,
			Size = UDim2.fromOffset(8, 8),
			AlwaysOnTop = true,
			LightInfluence = 0,
			ResetOnSpawn = false,
			Enabled = false,
		}, espFolder)
		dot = new("Frame", { Size = UDim2.fromScale(1, 1), BorderSizePixel = 0 }, dotBB)
		new("UICorner", { CornerRadius = UDim.new(1, 0) }, dot)
	end

	espCache[plr] = {
		char = char, hl = hl, bb = bb, box = box, boxStroke = boxStroke,
		corners = corners, cornerFrames = cornerFrames, dotBB = dotBB, dot = dot,
		hpBack = hpBack, hpFill = hpFill, nameLabel = nameLabel,
		distLabel = distLabel, toolLabel = toolLabel, nameBB = nameBB, infoBB = infoBB, lines = {},
	}
end

local function updateESPFor(plr, myRoot, cam)
	local char = plr.Character
	local hum = getHumanoid(char)
	local root = getRoot(char)

	if not (char and hum and root and hum.Health > 0 and isEnemy(plr, Flags.espTeam)) then
		clearESP(plr)
		return
	end

	local d = espCache[plr]
	if not d or d.char ~= char or not d.bb.Parent then
		buildESP(plr)
		d = espCache[plr]
	end
	if not d then
		return
	end

	local dist = myRoot and (myRoot.Position - root.Position).Magnitude or 0
	local inRange = dist <= Flags.espMaxDist
	d.bb.Enabled = inRange
	d.nameBB.Enabled = inRange and Flags.espName
	d.infoBB.Enabled = inRange and (Flags.espDist or Flags.espTool)
	d.hl.Enabled = inRange and Flags.espChams
	if d.dotBB then
		d.dotBB.Enabled = inRange and Flags.espHeadDot
	end
	if not inRange then
		hideLines(d)
		return
	end

	local color = espColorFor(plr)

	local fillT = Flags.chamsTrans
	if Flags.chamsPulse then
		fillT = math.clamp(fillT + math.sin(os.clock() * 3) * 0.25, 0, 1)
	end
	local chStyle = Flags.chamsStyle
	d.hl.FillColor = color
	d.hl.OutlineColor = color
	d.hl.FillTransparency = (chStyle == "Outline only") and 1 or fillT
	d.hl.OutlineTransparency = (chStyle == "Fill only") and 1 or 0

	local cornerStyle = Flags.espBoxStyle == "Corner"
	d.box.Visible = Flags.espBox or Flags.espFill
	d.boxStroke.Enabled = Flags.espBox and not cornerStyle
	d.boxStroke.Color = color
	d.corners.Visible = Flags.espBox and cornerStyle
	if cornerStyle then
		for _, f in ipairs(d.cornerFrames) do
			f.BackgroundColor3 = color
		end
	end
	if d.dot then
		d.dot.BackgroundColor3 = color
	end
	d.box.BackgroundColor3 = color
	d.box.BackgroundTransparency = Flags.espFill and Flags.fillTrans or 1

	d.hpBack.Visible = Flags.espHealth
	local frac = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
	d.hpFill.Size = UDim2.fromScale(1, frac)
	local hpCol
	if frac > 0.5 then
		hpCol = Color3.fromRGB(255, 220, 40):Lerp(Color3.fromRGB(60, 255, 100), (frac - 0.5) * 2)
	else
		hpCol = Color3.fromRGB(255, 50, 50):Lerp(Color3.fromRGB(255, 220, 40), frac * 2)
	end
	d.hpFill.BackgroundColor3 = hpCol

	d.nameLabel.Visible = Flags.espName
	d.nameLabel.TextColor3 = color
	local shownName = plr.Name
	if Flags.espNameType == "Display name" then
		shownName = plr.DisplayName
	elseif Flags.espNameType == "Both" then
		shownName = plr.DisplayName .. " (@" .. plr.Name .. ")"
	end
	if Flags.espHpText then
		local hp = math.floor(hum.Health + 0.5)
		local maxHp = math.floor(hum.MaxHealth + 0.5)
		d.nameLabel.Text = string.format("%s  [%d/%d]", shownName, hp, maxHp)
	else
		d.nameLabel.Text = shownName
	end

	d.distLabel.Visible = Flags.espDist
	d.distLabel.TextColor3 = color
	d.distLabel.Text = math.floor(dist) .. " st"

	local tool = char:FindFirstChildOfClass("Tool")
	d.toolLabel.Visible = Flags.espTool and tool ~= nil
	d.toolLabel.TextColor3 = color
	d.toolLabel.Text = tool and tool.Name or ""

	local used = 0
	if Flags.espSkeleton then
		local joints = char:FindFirstChild("UpperTorso") and R15Joints or R6Joints
		for _, pair in ipairs(joints) do
			local a = char:FindFirstChild(pair[1])
			local b = char:FindFirstChild(pair[2])
			if a and b then
				local pa, va = project(cam, a)
				local pb, vb = project(cam, b)
				if va and vb then
					used = used + 1
					setLine(getLine(d.lines, used), pa, pb, color, Flags.espLineThick)
				end
			end
		end
	end
	if Flags.espSnap then
		local pr, vr = project(cam, root)
		if vr then
			local vs = cam.ViewportSize
			local origin
			if Flags.snapOrigin == "Top" then
				origin = Vector2.new(vs.X / 2, 0)
			elseif Flags.snapOrigin == "Center" then
				origin = Vector2.new(vs.X / 2, vs.Y / 2)
			else
				origin = Vector2.new(vs.X / 2, vs.Y)
			end
			used = used + 1
			setLine(getLine(d.lines, used), origin, pr, color, Flags.espLineThick)
		end
	end
	if Flags.espLookDir then
		local head = char:FindFirstChild("Head")
		if head then
			local pa, va = projectPos(cam, head.Position)
			local pb, vb = projectPos(cam, head.Position + head.CFrame.LookVector * 5)
			if va and vb then
				used = used + 1
				setLine(getLine(d.lines, used), pa, pb, color, Flags.espLineThick)
			end
		end
	end

	if Flags.espArrows then
		local vs2 = cam.ViewportSize
		local p = cam:WorldToViewportPoint(root.Position)
		local off = p.Z <= 0 or p.X < 0 or p.X > vs2.X or p.Y < 0 or p.Y > vs2.Y
		if off then
			local rel = cam.CFrame:PointToObjectSpace(root.Position)
			local v2 = Vector2.new(rel.X, -rel.Y)
			if v2.Magnitude < 0.5 then
				v2 = Vector2.new(0, 1)
			end
			local dir = v2.Unit
			local radius = math.min(Flags.arrowRadius, vs2.Y / 2 - 20)
			local tip = vs2 / 2 + dir * radius
			local size = Flags.arrowSize
			local b1 = tip - rot2(dir, math.rad(28)) * size
			local b2 = tip - rot2(dir, -math.rad(28)) * size
			used = used + 1
			setLine(getLine(d.lines, used), tip, b1, color, 2)
			used = used + 1
			setLine(getLine(d.lines, used), tip, b2, color, 2)
			used = used + 1
			setLine(getLine(d.lines, used), b1, b2, color, 2)
		end
	end

	for i = used + 1, #d.lines do
		d.lines[i].Visible = false
	end
end

local function updateESP(cam)
	if not cam then
		return
	end
	local myRoot = getRoot(player.Character)
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= player then
			updateESPFor(plr, myRoot, cam)
		end
	end
end

track(Players.PlayerRemoving:Connect(clearESP))

--========================================================
-- NPC
--========================================================
do
	local timer = 99
	X.npcList = {}

	local function isPlayerModel(model)
		return Players:GetPlayerFromCharacter(model) ~= nil
	end

	function X.scanNpcs()
		local list = {}
		for _, d in ipairs(workspace:GetDescendants()) do
			if d:IsA("Humanoid") and d.Health > 0 then
				local model = d.Parent
				if model and model:IsA("Model") and not isPlayerModel(model) then
					local root = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
					if root then
						list[#list + 1] = { model = model, hum = d, root = root, name = model.Name }
					end
				end
			end
		end
		X.npcList = list
		return list
	end

	function X.npcUpdate(dt)
		timer = timer + dt
		if timer >= Flags.npcScanRate then
			timer = 0
			if Flags.espNpc or Flags.aimNpc then
				X.scanNpcs()
			elseif #X.npcList > 0 then
				X.npcList = {}
			end
		end
	end

	local NPC_COLOR = Color3.fromRGB(255, 190, 60)
	local cache = {}

	local function clearOne(model)
		local d = cache[model]
		if d then
			d.hl:Destroy()
			d.bb:Destroy()
			cache[model] = nil
		end
	end

	local function clearAll()
		for m in pairs(cache) do
			clearOne(m)
		end
	end

	local function build(entry)
		clearOne(entry.model)
		local hl = new("Highlight", {
			Adornee = entry.model,
			DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
			FillColor = NPC_COLOR,
			OutlineColor = NPC_COLOR,
			FillTransparency = 0.6,
			OutlineTransparency = 0,
		}, espFolder)

		local bb = new("BillboardGui", {
			Adornee = entry.root,
			Size = UDim2.fromOffset(200, 50),
			StudsOffset = Vector3.new(0, 3, 0),
			AlwaysOnTop = true,
			LightInfluence = 0,
			ResetOnSpawn = false,
		}, espFolder)

		local nameLabel = new("TextLabel", {
			Size = UDim2.new(1, 0, 0, 16),
			BackgroundTransparency = 1,
			TextColor3 = NPC_COLOR,
			Font = Enum.Font.GothamBold,
			TextSize = 13,
			TextStrokeTransparency = 0.3,
		}, bb)

		local hpBack = new("Frame", {
			Size = UDim2.new(1, 0, 0, 4),
			Position = UDim2.new(0, 0, 0, 18),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BorderSizePixel = 0,
		}, bb)
		local hpFill = new("Frame", { Size = UDim2.fromScale(1, 1), BorderSizePixel = 0 }, hpBack)

		local distLabel = new("TextLabel", {
			Size = UDim2.new(1, 0, 0, 14),
			Position = UDim2.new(0, 0, 0, 24),
			BackgroundTransparency = 1,
			TextColor3 = NPC_COLOR,
			Font = Enum.Font.Gotham,
			TextSize = 12,
			TextStrokeTransparency = 0.3,
		}, bb)

		cache[entry.model] = { hl = hl, bb = bb, nameLabel = nameLabel, hpBack = hpBack, hpFill = hpFill, distLabel = distLabel }
		return cache[entry.model]
	end

	function X.npcEspUpdate()
		if not Flags.espNpc then
			if next(cache) ~= nil then
				clearAll()
			end
			return
		end

		local myRoot = getRoot(player.Character)
		local alive = {}

		for _, entry in ipairs(X.npcList) do
			if entry.model.Parent and entry.hum.Health > 0 then
				local dist = myRoot and (myRoot.Position - entry.root.Position).Magnitude or 0
				if dist <= Flags.espMaxDist then
					alive[entry.model] = true
					local d = cache[entry.model] or build(entry)
					d.nameLabel.Text = entry.name
					local frac = math.clamp(entry.hum.Health / math.max(entry.hum.MaxHealth, 1), 0, 1)
					d.hpFill.Size = UDim2.fromScale(frac, 1)
					d.hpFill.BackgroundColor3 = Color3.fromRGB(255, 60, 60):Lerp(Color3.fromRGB(60, 255, 120), frac)
					d.distLabel.Text = math.floor(dist) .. " st"
				end
			end
		end

		for m in pairs(cache) do
			if not alive[m] then
				clearOne(m)
			end
		end
	end

	track(RunService.Heartbeat:Connect(function()
		for m in pairs(cache) do
			if not m.Parent then
				clearOne(m)
			end
		end
	end))
end

--========================================================
-- AIMBOT
--========================================================
local fovCircle = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	BackgroundTransparency = 1,
	Visible = false,
}, gui)

do
	local fovFill = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0 }, fovCircle)
	local fovFillCorner = new("UICorner", { CornerRadius = UDim.new(0, 0) }, fovFill)
	reg(fovFill, "BackgroundColor3")

	local fovCircleRing = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0 }, fovCircle)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, fovCircleRing)
	local fovStroke = new("UIStroke", { Thickness = 1.5, Transparency = 0.3 }, fovCircleRing)
	reg(fovStroke, "Color")

	local fovSquareRing = new("Frame", {
		Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false,
	}, fovCircle)
	local fovSquareStroke = new("UIStroke", { Thickness = 1.5, Transparency = 0.3 }, fovSquareRing)
	reg(fovSquareStroke, "Color")

	local fovCrossH = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, 0, 0, 2), BorderSizePixel = 0, Visible = false,
	}, fovCircle)
	local fovCrossV = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0, 2, 1, 0), BorderSizePixel = 0, Visible = false,
	}, fovCircle)
	reg(fovCrossH, "BackgroundColor3")
	reg(fovCrossV, "BackgroundColor3")

	local fovDot = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(6, 6), BorderSizePixel = 0, Visible = false,
	}, fovCircle)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, fovDot)
	reg(fovDot, "BackgroundColor3")

	local fovCorners = {}
	do
		local defs = {
			{ anchor = Vector2.new(0, 0), pos = UDim2.fromScale(0, 0) },
			{ anchor = Vector2.new(1, 0), pos = UDim2.fromScale(1, 0) },
			{ anchor = Vector2.new(0, 1), pos = UDim2.fromScale(0, 1) },
			{ anchor = Vector2.new(1, 1), pos = UDim2.fromScale(1, 1) },
		}
		local armLen, thick = 14, 2
		for i, def in ipairs(defs) do
			local h = new("Frame", {
				AnchorPoint = def.anchor, Position = def.pos,
				Size = UDim2.fromOffset(armLen, thick), BorderSizePixel = 0, Visible = false,
			}, fovCircle)
			local v = new("Frame", {
				AnchorPoint = def.anchor, Position = def.pos,
				Size = UDim2.fromOffset(thick, armLen), BorderSizePixel = 0, Visible = false,
			}, fovCircle)
			reg(h, "BackgroundColor3")
			reg(v, "BackgroundColor3")
			fovCorners[i] = { h = h, v = v }
		end
	end

	function X.updateFovShape()
		local style = Flags.aimFovStyle
		local isCircle = style == "Circle"
		local isSquare = style == "Square"
		local isCross = style == "Cross"
		local isDot = style == "Dot"
		local isCorners = style == "Corners"

		fovCircleRing.Visible = isCircle
		fovSquareRing.Visible = isSquare
		fovCrossH.Visible = isCross
		fovCrossV.Visible = isCross
		fovDot.Visible = isDot
		for _, c in ipairs(fovCorners) do
			c.h.Visible = isCorners
			c.v.Visible = isCorners
		end

		fovFillCorner.CornerRadius = isCircle and UDim.new(1, 0) or UDim.new(0, 0)
		fovFill.BackgroundColor3 = accent
		fovFill.BackgroundTransparency = (Flags.aimFovFill and (isCircle or isSquare)) and 0.88 or 1
		fovCrossH.BackgroundColor3 = accent
		fovCrossV.BackgroundColor3 = accent
		fovDot.BackgroundColor3 = accent
		for _, c in ipairs(fovCorners) do
			c.h.BackgroundColor3 = accent
			c.v.BackgroundColor3 = accent
		end
	end
end

local function candidateParts(char)
	local mode = Flags.aimHitbox
	local head = char:FindFirstChild("Head")
	local torso = char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso")
	local root = char:FindFirstChild("HumanoidRootPart")
	if mode == "Head" then
		return { head }
	elseif mode == "Torso" then
		return { torso }
	elseif mode == "Root" then
		return { root }
	end
	return { head, torso, root }
end

local function pickPart(char, cam, mousePos, ignoreFov)
	local hum = getHumanoid(char)
	local root = getRoot(char)
	if not (hum and root and hum.Health > 0) then
		return nil
	end

	local myRoot = getRoot(player.Character)
	if myRoot and (myRoot.Position - root.Position).Magnitude > Flags.aimDist then
		return nil
	end

	local bestPart, bestPx = nil, ignoreFov and math.huge or Flags.aimFov
	for _, part in ipairs(candidateParts(char)) do
		if part then
			local pos = cam:WorldToViewportPoint(part.Position)
			if pos.Z > 0 then
				local px = (Vector2.new(pos.X, pos.Y) - mousePos).Magnitude
				if px < bestPx and (not Flags.aimVis or isVisible(part, char)) then
					bestPart, bestPx = part, px
				end
			end
		end
	end
	return bestPart, bestPx, hum
end

local function getTarget(cam, mousePos)
	local bestChar, bestPart, bestScore = nil, nil, math.huge

	local function consider(char)
		local part, px, hum = pickPart(char, cam, mousePos, false)
		if part then
			local score = px
			if Flags.aimPriority == "Distance" then
				score = (cam.CFrame.Position - part.Position).Magnitude
			elseif Flags.aimPriority == "Health" then
				score = hum.Health
			end
			if score < bestScore then
				bestChar, bestPart, bestScore = char, part, score
			end
		end
	end

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= player and plr.Character and not ignored[plr] and isEnemy(plr, Flags.aimTeam) then
			consider(plr.Character)
		end
	end

	if Flags.aimNpc then
		for _, entry in ipairs(X.npcList) do
			if entry.model.Parent then
				consider(entry.model)
			end
		end
	end

	return bestChar, bestPart
end

local aimToggled = false
local aimCurrent = nil
local lockedChar = nil

local function aimActive()
	local mode = Flags.aimMode
	if mode == "Always" then
		return true
	elseif mode == "Toggle" then
		return aimToggled
	end
	return isBindDown(Flags.aimKey)
end

local function runAimbot(dt)
	aimCurrent = nil
	local cam = workspace.CurrentCamera
	local show = Flags.aimOn and Flags.aimDrawFov
	fovCircle.Visible = show
	if not cam or not Flags.aimOn then
		lockedChar = nil
		return
	end

	local mousePos = UIS:GetMouseLocation()
	if Flags.aimFovCenter then
		local center = cam.ViewportSize * 0.5
		mousePos = Vector2.new(center.X, center.Y)
	end
	if show then
		X.updateFovShape()
		fovCircle.Size = UDim2.fromOffset(Flags.aimFov * 2, Flags.aimFov * 2)
		fovCircle.Position = UDim2.fromOffset(mousePos.X, mousePos.Y)
	end

	if not aimActive() then
		lockedChar = nil
		return
	end

	local char, part
	if Flags.aimSticky and lockedChar and lockedChar.Parent then
		part = pickPart(lockedChar, cam, mousePos, true)
		char = part and lockedChar or nil
	end
	if not part then
		char, part = getTarget(cam, mousePos)
	end
	lockedChar = char
	aimCurrent = part

	if part then
		local aimPos = part.Position + part.AssemblyLinearVelocity * Flags.aimPredict
		local goal = CFrame.lookAt(cam.CFrame.Position, aimPos)
		if Flags.aimShake > 0 then
			local sh = math.rad(Flags.aimShake)
			goal = goal * CFrame.Angles((math.random() - 0.5) * sh, (math.random() - 0.5) * sh, 0)
		end
		local alpha = math.clamp(dt * 60 / math.max(Flags.aimSmooth, 1), 0, 1)
		cam.CFrame = cam.CFrame:Lerp(goal, alpha)
	end
end

--========================================================
-- CELOWNIK (CROSSHAIR)
--========================================================
local crossFrame = new("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	Visible = false,
}, gui)
local crossLines = {}
for i = 1, 4 do
	crossLines[i] = new("Frame", { BorderSizePixel = 0 }, crossFrame)
end

local function updateCrosshair()
	crossFrame.Visible = Flags.crosshair
	if not Flags.crosshair then
		return
	end
	local size, gap, th = Flags.chSize, Flags.chGap, Flags.chThick
	local c = accent
	for _, l in ipairs(crossLines) do
		l.BackgroundColor3 = c
	end
	crossLines[1].Size = UDim2.fromOffset(th, size)
	crossLines[1].Position = UDim2.new(0.5, -th / 2, 0.5, -gap - size)
	crossLines[2].Size = UDim2.fromOffset(th, size)
	crossLines[2].Position = UDim2.new(0.5, -th / 2, 0.5, gap)
	crossLines[3].Size = UDim2.fromOffset(size, th)
	crossLines[3].Position = UDim2.new(0.5, -gap - size, 0.5, -th / 2)
	crossLines[4].Size = UDim2.fromOffset(size, th)
	crossLines[4].Position = UDim2.new(0.5, gap, 0.5, -th / 2)
end

--========================================================
-- WATERMARK + LISTA FUNKCJI
--========================================================
local watermark = new("TextLabel", {
	Size = UDim2.fromOffset(280, 22),
	Position = UDim2.new(1, -290, 0, 10),
	BackgroundColor3 = Theme.bg,
	BorderSizePixel = 0,
	TextColor3 = Theme.text,
	Font = Enum.Font.GothamBold,
	TextSize = 12,
	Visible = false,
}, gui)
stroke(watermark)
local wmLine = new("Frame", { Size = UDim2.new(1, 0, 0, 2), BorderSizePixel = 0 }, watermark)
reg(wmLine, "BackgroundColor3")

local featList = new("TextLabel", {
	Position = UDim2.fromOffset(10, 10),
	Size = UDim2.fromOffset(180, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
	BackgroundTransparency = 1,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextYAlignment = Enum.TextYAlignment.Top,
	Font = Enum.Font.GothamBold,
	TextSize = 13,
	TextStrokeTransparency = 0.5,
	Text = "",
	Visible = false,
}, gui)
reg(featList, "TextColor3")

local featureNames = {
	{ "aimOn", "Aimbot" }, { "trigOn", "Triggerbot" }, { "espOn", "ESP" }, { "speedOn", "Speed" }, { "jumpOn", "Jump power" },
	{ "bhop", "Bunny hop" }, { "infJump", "Infinite jump" }, { "noclip", "Noclip" }, { "flyOn", "Fly" },
	{ "spinOn", "Anti-aim" }, { "gravOn", "Gravity" }, { "ctpOn", "Click TP" }, { "fovOn", "FOV changer" },
	{ "crosshair", "Crosshair" }, { "fullbright", "Fullbright" }, { "timeOn", "Time changer" },
	{ "antiAfk", "Anti-AFK" }, { "selfChams", "Self chams" }, { "auraOn", "Aura" },
	{ "trailOn", "Trail" }, { "jumpCircles", "Jump circles" }, { "ambOn", "Ambient particles" },
	{ "ccOn", "Color grading" }, { "bloomOn", "Bloom" }, { "radarOn", "Radar" },
	{ "orbsOn", "Orbs" }, { "atmOn", "Atmosphere" }, { "sunOn", "Sun rays" }, { "stepFx", "Step dust" },
	{ "landFx", "Landing shockwave" }, { "autoStrafe", "Auto strafe" }, { "edgeJump", "Edge jump" },
	{ "thirdOn", "Third person" }, { "freecamOn", "Freecam" }, { "carFly", "Car fly" },
	{ "carNitro", "Nitro" }, { "grabOn", "Grab tool" }, { "flingOn", "Walkfling" }, { "vehEsp", "Vehicle ESP" },
	{ "espFootsteps", "Footstep ESP" }, { "dofOn", "Depth of field" }, { "skyOn", "Custom sky" }, { "espNpc", "NPC ESP" }, { "aimNpc", "Aimbot: NPCs" },
	{ "deathLog", "Death log" }, { "hbOn", "Hitbox expander" },
	{ "staffList", "Staff banner" },
	{ "rapidOn", "Rapid fire" }, { "hatOn", "Chinese hat" }, { "tracerOn", "Tracers" },
	{ "voidOn", "Anti-void" }, { "targetHud", "Target HUD" }, { "kbList", "Keybind list" },
}

local fps = 60
local uiTimer = 0

--========================================================
-- MISC: ruch, noclip, fly, anti-aim, teleport, spectate
--========================================================
local noclipOrig = {}

local function steppedStep()
	X.flingStepped()
	local char = player.Character
	if Flags.noclip and char then
		for _, p in ipairs(char:GetDescendants()) do
			if p:IsA("BasePart") then
				if noclipOrig[p] == nil then
					noclipOrig[p] = p.CanCollide
				end
				p.CanCollide = false
			end
		end
	elseif next(noclipOrig) ~= nil then
		for p, v in pairs(noclipOrig) do
			if p.Parent then
				p.CanCollide = v
			end
		end
		noclipOrig = {}
	end
end

local function heartbeatStep(dt)
	setProp(workspace, "gravity", "Gravity", Flags.gravOn, Flags.gravVal)
	setProp(Lighting, "clock", "ClockTime", Flags.timeOn, Flags.timeVal)
	setProp(Lighting, "bright", "Brightness", Flags.fullbright, 2)
	setProp(Lighting, "shadows", "GlobalShadows", Flags.fullbright, false)
	setProp(Lighting, "ambient", "Ambient", Flags.fullbright, Color3.fromRGB(200, 200, 200))
	setProp(Lighting, "outambient", "OutdoorAmbient", Flags.fullbright, Color3.fromRGB(200, 200, 200))
	setProp(Lighting, "fogend", "FogEnd", Flags.fullbright, 1e9)

	local char = player.Character
	local hum = getHumanoid(char)
	local root = getRoot(char)
	local cam = workspace.CurrentCamera
	if not (hum and root and cam) then
		return
	end

	setProp(hum, "speed", "WalkSpeed", Flags.speedOn, Flags.speedVal)
	if Flags.jumpOn then
		hum.UseJumpPower = true
	end
	setProp(hum, "jump", "JumpPower", Flags.jumpOn, Flags.jumpVal)

	if Flags.bhop and UIS:IsKeyDown(Enum.KeyCode.Space) and hum.FloorMaterial ~= Enum.Material.Air then
		hum:ChangeState(Enum.HumanoidStateType.Jumping)
	end

	if Flags.autoStrafe and hum.FloorMaterial == Enum.Material.Air and hum.MoveDirection.Magnitude > 0.1 then
		local v = root.AssemblyLinearVelocity
		local spd = math.max(Vector3.new(v.X, 0, v.Z).Magnitude, hum.WalkSpeed)
		spd = math.min(spd + Flags.strafeAccel * dt, Flags.strafeMax)
		local md = hum.MoveDirection.Unit
		root.AssemblyLinearVelocity = Vector3.new(md.X * spd, v.Y, md.Z * spd)
	end

	if Flags.edgeJump and hum.FloorMaterial ~= Enum.Material.Air and hum.MoveDirection.Magnitude > 0.1 then
		rayParams.FilterDescendantsInstances = { char }
		local ahead = root.Position + hum.MoveDirection.Unit * 2.2
		local res = workspace:Raycast(ahead, Vector3.new(0, -(hum.HipHeight + root.Size.Y / 2 + 3), 0), rayParams)
		if not res then
			hum:ChangeState(Enum.HumanoidStateType.Jumping)
		end
	end

	if Flags.flyOn then
		local dir = Vector3.new(0, 0, 0)
		if UIS:IsKeyDown(Enum.KeyCode.W) then dir = dir + cam.CFrame.LookVector end
		if UIS:IsKeyDown(Enum.KeyCode.S) then dir = dir - cam.CFrame.LookVector end
		if UIS:IsKeyDown(Enum.KeyCode.D) then dir = dir + cam.CFrame.RightVector end
		if UIS:IsKeyDown(Enum.KeyCode.A) then dir = dir - cam.CFrame.RightVector end
		if UIS:IsKeyDown(Enum.KeyCode.Space) then dir = dir + Vector3.new(0, 1, 0) end
		if UIS:IsKeyDown(Enum.KeyCode.LeftControl) then dir = dir - Vector3.new(0, 1, 0) end
		if dir.Magnitude > 0 then
			dir = dir.Unit
		end
		root.AssemblyLinearVelocity = dir * Flags.flySpeed
	end

	local aaActive = Flags.spinOn and X.aaShouldApply(hum, root)
	setProp(hum, "autorotate", "AutoRotate", aaActive, false)
	if aaActive then
		root.CFrame = CFrame.new(root.Position) * CFrame.Angles(0, X.aaYaw(dt, cam, root), 0)
	end
	X.aaApplyLean(char, hum, aaActive, aaActive and X.aaPitch(dt) or 0)

	X.vehHeartbeat(dt)
end

local function teleportToPlayer(plr)
	local targetRoot = plr and getRoot(plr.Character)
	local myRoot = getRoot(player.Character)
	if targetRoot and myRoot then
		myRoot.CFrame = targetRoot.CFrame * CFrame.new(0, 0, 3)
		return true
	end
	return false
end

local function spectatePlayer(plr)
	local hum = plr and getHumanoid(plr.Character)
	local cam = workspace.CurrentCamera
	if hum and cam then
		cam.CameraSubject = hum
		return true
	end
	return false
end

local function stopSpectate()
	local hum = getHumanoid(player.Character)
	local cam = workspace.CurrentCamera
	if hum and cam then
		cam.CameraSubject = hum
	end
end

track(UIS.JumpRequest:Connect(function()
	if Flags.infJump then
		local hum = getHumanoid(player.Character)
		if hum then
			hum:ChangeState(Enum.HumanoidStateType.Jumping)
		end
	end
end))

track(player.Idled:Connect(function()
	if Flags.antiAfk then
		local vu = game:GetService("VirtualUser")
		vu:CaptureController()
		vu:ClickButton2(Vector2.new())
	end
end))

--========================================================
-- EFEKTY
--========================================================
local function fxColor()
	local mode = Flags.fxColor
	if mode == "Rainbow" then
		return Color3.fromHSV((os.clock() * 0.25) % 1, 0.9, 1)
	elseif mode == "Custom" then
		return Color3.fromHSV(Flags.fxHue / 360, 1, 1)
	elseif mode == "White" then
		return Color3.new(1, 1, 1)
	end
	return accent
end

local function kp(t, v)
	return NumberSequenceKeypoint.new(t, v)
end

local TEX_SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local TEX_FIRE = "rbxasset://textures/particles/fire_main.dds"
local TEX_SMOKE = "rbxasset://textures/particles/smoke_main.dds"

local function newEmitterPart(pos)
	return new("Part", {
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Transparency = 1,
		Size = Vector3.new(0.2, 0.2, 0.2),
		CFrame = CFrame.new(pos),
	}, workspace)
end

local selfHl
local function updateSelfChams()
	local char = player.Character
	if Flags.selfChams and char then
		if not selfHl or selfHl.Adornee ~= char then
			if selfHl then
				selfHl:Destroy()
			end
			selfHl = new("Highlight", {
				Adornee = char,
				DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
			}, espFolder)
		end
		local c = fxColor()
		selfHl.FillColor = c
		selfHl.OutlineColor = c
		selfHl.FillTransparency = Flags.selfChamsTrans
	elseif selfHl then
		selfHl:Destroy()
		selfHl = nil
	end
end

local auraEmitter, auraStyle
local function buildAura(root, style)
	local texture = TEX_SPARK
	if style == "Fire" then texture = TEX_FIRE elseif style == "Smoke" then texture = TEX_SMOKE end
	local e = new("ParticleEmitter", {
		Texture = texture, Lifetime = NumberRange.new(0.6, 1.2), Speed = NumberRange.new(1, 3),
		SpreadAngle = Vector2.new(180, 180), Size = NumberSequence.new({ kp(0, 0.7), kp(1, 0) }),
		Transparency = NumberSequence.new({ kp(0, 0.2), kp(1, 1) }), LightEmission = 1,
		Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-60, 60), Rate = 30,
	}, root)
	if style == "Fire" then
		e.Acceleration = Vector3.new(0, 6, 0); e.SpreadAngle = Vector2.new(25, 25); e.Lifetime = NumberRange.new(0.5, 1); e.Speed = NumberRange.new(2, 4)
	elseif style == "Smoke" then
		e.Acceleration = Vector3.new(0, 2, 0); e.LightEmission = 0; e.Lifetime = NumberRange.new(1.2, 2.2)
		e.Size = NumberSequence.new({ kp(0, 1), kp(1, 3) }); e.Transparency = NumberSequence.new({ kp(0, 0.5), kp(1, 1) })
	end
	return e
end

local function updateAura()
	local root = getRoot(player.Character)
	if Flags.auraOn and root then
		if not auraEmitter or auraEmitter.Parent ~= root or auraStyle ~= Flags.auraStyle then
			if auraEmitter then auraEmitter:Destroy() end
			auraStyle = Flags.auraStyle
			auraEmitter = buildAura(root, auraStyle)
		end
		auraEmitter.Color = ColorSequence.new(fxColor())
		auraEmitter.Rate = Flags.auraRate
	elseif auraEmitter then
		auraEmitter:Destroy()
		auraEmitter = nil
	end
end

local trailObj
local function destroyTrail()
	if trailObj then
		trailObj.trail:Destroy(); trailObj.a0:Destroy(); trailObj.a1:Destroy(); trailObj = nil
	end
end
local function updateTrail()
	local root = getRoot(player.Character)
	if Flags.trailOn and root then
		if not trailObj or trailObj.trail.Parent ~= root then
			destroyTrail()
			local a0 = new("Attachment", {}, root)
			local a1 = new("Attachment", {}, root)
			local t = new("Trail", {
				Attachment0 = a0, Attachment1 = a1, LightEmission = 1, FaceCamera = true,
				MinLength = 0.05, Transparency = NumberSequence.new({ kp(0, 0.2), kp(1, 1) }),
			}, root)
			trailObj = { a0 = a0, a1 = a1, trail = t }
		end
		trailObj.a0.Position = Vector3.new(0, Flags.trailWidth, 0)
		trailObj.a1.Position = Vector3.new(0, -Flags.trailWidth, 0)
		trailObj.trail.Lifetime = Flags.trailLife
		if Flags.fxColor == "Rainbow" then
			local h = (os.clock() * 0.3) % 1
			trailObj.trail.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromHSV(h, 0.9, 1)),
				ColorSequenceKeypoint.new(0.5, Color3.fromHSV((h + 0.15) % 1, 0.9, 1)),
				ColorSequenceKeypoint.new(1, Color3.fromHSV((h + 0.3) % 1, 0.9, 1)),
			})
		else
			trailObj.trail.Color = ColorSequence.new(fxColor())
		end
	else
		destroyTrail()
	end
end

local lastJumpState
local function spawnRing(pos, radius)
	radius = radius or 9
	local ring = new("Part", {
		Shape = Enum.PartType.Cylinder, Material = Enum.Material.Neon, Color = fxColor(),
		Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false,
		Transparency = 0.2, Size = Vector3.new(0.15, 2, 2),
		CFrame = CFrame.new(pos) * CFrame.Angles(0, 0, math.pi / 2),
	}, workspace)
	TweenService:Create(ring, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.15, radius, radius), Transparency = 1,
	}):Play()
	Debris:AddItem(ring, 0.7)
end
local function updateJumpCircles()
	local char = player.Character
	local hum = getHumanoid(char)
	local root = getRoot(char)
	if not (hum and root) then lastJumpState = nil; return end
	local st = hum:GetState()
	if Flags.jumpCircles and st == Enum.HumanoidStateType.Jumping and lastJumpState ~= Enum.HumanoidStateType.Jumping then
		local feetY = root.Position.Y - (hum.HipHeight + root.Size.Y / 2) + 0.1
		spawnRing(Vector3.new(root.Position.X, feetY, root.Position.Z))
	end
	lastJumpState = st
end

local ambPart, ambEmitter, ambType
local function destroyAmbient()
	if ambPart then ambPart:Destroy() end
	ambPart, ambEmitter, ambType = nil, nil, nil
end
local function buildAmbient(kind)
	local part = new("Part", {
		Name = "HVH_Ambient", Anchored = true, CanCollide = false, CanQuery = false,
		CanTouch = false, CastShadow = false, Transparency = 1,
	}, workspace)
	local e = new("ParticleEmitter", { Texture = TEX_SPARK, Rotation = NumberRange.new(0, 360), Rate = 100 }, part)
	if kind == "Snow" then
		part.Size = Vector3.new(90, 1, 90); e.EmissionDirection = Enum.NormalId.Bottom; e.Lifetime = NumberRange.new(8, 10)
		e.Speed = NumberRange.new(6, 10); e.SpreadAngle = Vector2.new(30, 30); e.Acceleration = Vector3.new(2, 0, 1)
		e.Size = NumberSequence.new(0.35); e.Transparency = NumberSequence.new({ kp(0, 0.1), kp(0.9, 0.2), kp(1, 1) })
		e.LightEmission = 0.3; e.Color = ColorSequence.new(Color3.new(1, 1, 1)); e.RotSpeed = NumberRange.new(-40, 40)
	elseif kind == "Fireflies" then
		part.Size = Vector3.new(70, 25, 70); e.EmissionDirection = Enum.NormalId.Top; e.Lifetime = NumberRange.new(4, 7)
		e.Speed = NumberRange.new(0.5, 2); e.SpreadAngle = Vector2.new(180, 180); e.Size = NumberSequence.new(0.4)
		e.Transparency = NumberSequence.new({ kp(0, 1), kp(0.2, 0.2), kp(0.8, 0.2), kp(1, 1) }); e.LightEmission = 1
	elseif kind == "Petals" then
		part.Size = Vector3.new(90, 1, 90); e.EmissionDirection = Enum.NormalId.Bottom; e.Lifetime = NumberRange.new(9, 12)
		e.Speed = NumberRange.new(3, 5); e.SpreadAngle = Vector2.new(35, 35); e.Acceleration = Vector3.new(3, 0, 2)
		e.Size = NumberSequence.new(0.5); e.Transparency = NumberSequence.new({ kp(0, 0.1), kp(0.9, 0.2), kp(1, 1) })
		e.LightEmission = 0.1; e.Color = ColorSequence.new(Color3.fromRGB(255, 170, 200)); e.RotSpeed = NumberRange.new(-90, 90)
	elseif kind == "Ash" then
		part.Size = Vector3.new(90, 1, 90); e.EmissionDirection = Enum.NormalId.Bottom; e.Lifetime = NumberRange.new(10, 14)
		e.Speed = NumberRange.new(2, 4); e.SpreadAngle = Vector2.new(30, 30); e.Acceleration = Vector3.new(1, 0.2, 0)
		e.Size = NumberSequence.new(0.3); e.Transparency = NumberSequence.new({ kp(0, 0.3), kp(0.9, 0.4), kp(1, 1) })
		e.LightEmission = 0; e.Color = ColorSequence.new(Color3.fromRGB(150, 150, 150)); e.RotSpeed = NumberRange.new(-30, 30)
	else
		part.Size = Vector3.new(60, 1, 60); e.EmissionDirection = Enum.NormalId.Top; e.Lifetime = NumberRange.new(3, 5)
		e.Speed = NumberRange.new(3, 6); e.SpreadAngle = Vector2.new(25, 25); e.Acceleration = Vector3.new(0, 4, 0)
		e.Size = NumberSequence.new({ kp(0, 0.35), kp(1, 0) }); e.Transparency = NumberSequence.new({ kp(0, 0), kp(1, 1) })
		e.LightEmission = 1; e.Color = ColorSequence.new(Color3.fromRGB(255, 120, 30))
	end
	return part, e
end
local function updateAmbient(cam)
	if Flags.ambOn and cam then
		if not ambPart or not ambPart.Parent or ambType ~= Flags.ambType then
			destroyAmbient(); ambType = Flags.ambType; ambPart, ambEmitter = buildAmbient(ambType)
		end
		local pos = cam.CFrame.Position
		if ambType == "Snow" or ambType == "Petals" or ambType == "Ash" then
			ambPart.CFrame = CFrame.new(pos + Vector3.new(0, 35, 0))
		elseif ambType == "Fireflies" then
			ambPart.CFrame = CFrame.new(pos); ambEmitter.Color = ColorSequence.new(fxColor())
		else
			ambPart.CFrame = CFrame.new(pos - Vector3.new(0, 15, 0))
		end
		ambEmitter.Rate = Flags.ambRate
	elseif ambPart then
		destroyAmbient()
	end
end

local hitSounds = {
	Ping = "rbxasset://sounds/electronicpingshort.wav", Bass = "rbxasset://sounds/bass.mp3",
	Snap = "rbxasset://sounds/snap.mp3", Click = "rbxasset://sounds/clickfast.wav",
	Switch = "rbxasset://sounds/switch.mp3", Button = "rbxasset://sounds/button.wav",
}
local hitSound = new("Sound", { SoundId = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.8 }, gui)
local hitState, markerUntil, markerKill = {}, 0, false
local markerFrame = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(0, 0), BackgroundTransparency = 1, Visible = false }, gui)
local markerLines, markerDefs = {}, { { 7, -7, 45 }, { -7, 7, 45 }, { -7, -7, -45 }, { 7, 7, -45 } }
for i, def in ipairs(markerDefs) do
	markerLines[i] = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(def[1], def[2]), Size = UDim2.fromOffset(2, 8), Rotation = def[3], BorderSizePixel = 0, BackgroundColor3 = Color3.new(1, 1, 1) }, markerFrame)
end
local RED = Color3.fromRGB(255, 60, 60)

local function triggerHit(plr, char, damage, killed, hpLeft)
	local head = char:FindFirstChild("Head") or getRoot(char)
	if killed then X.log("Killed " .. plr.Name, RED) else X.log(string.format("Hit %s  -%d  (%d hp left)", plr.Name, math.floor(damage + 0.5), math.floor(hpLeft + 0.5)), Color3.new(1, 1, 1)) end
	if Flags.hitMarker then markerUntil = os.clock() + 0.3; markerKill = killed end
	if Flags.hitSound then hitSound.SoundId = hitSounds[Flags.hitSoundType] or hitSounds.Ping; hitSound.PlaybackSpeed = Flags.hitPitch * (killed and 0.8 or 1); hitSound:Play() end
	if head and Flags.hitParticles then
		local p = newEmitterPart(head.Position)
		local e = new("ParticleEmitter", { Texture = TEX_SPARK, Lifetime = NumberRange.new(0.4, 0.8), Speed = NumberRange.new(8, 16), SpreadAngle = Vector2.new(180, 180), Size = NumberSequence.new({ kp(0, 0.5), kp(1, 0) }), Transparency = NumberSequence.new({ kp(0, 0), kp(1, 1) }), LightEmission = 1, Rotation = NumberRange.new(0, 360), Color = ColorSequence.new(killed and RED or fxColor()), Rate = 0 }, p)
		e:Emit(killed and 40 or 14); Debris:AddItem(p, 1.5)
	end
	local myRoot = getRoot(player.Character)
	if killed and Flags.killBeam and myRoot and head then
		local pA = newEmitterPart(myRoot.Position + Vector3.new(0, 1, 0)); local pB = newEmitterPart(head.Position)
		local a0 = new("Attachment", {}, pA); local a1 = new("Attachment", {}, pB)
		new("Beam", { Attachment0 = a0, Attachment1 = a1, Width0 = 0.35, Width1 = 0.1, LightEmission = 1, FaceCamera = true, Segments = 1, Color = ColorSequence.new(fxColor()), Transparency = NumberSequence.new({ kp(0, 0), kp(1, 0.6) }) }, pA)
		Debris:AddItem(pA, 0.4); Debris:AddItem(pB, 0.4)
	end
	if head and Flags.hitDmg then
		local bb = new("BillboardGui", { Adornee = head, Size = UDim2.fromOffset(90, 24), StudsOffset = Vector3.new(0, 2, 0), AlwaysOnTop = true }, espFolder)
		local lbl = new("TextLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = (killed and "KILL " or "-") .. math.floor(damage + 0.5), TextColor3 = killed and RED or Color3.new(1, 1, 1), Font = Enum.Font.GothamBold, TextSize = 16, TextStrokeTransparency = 0.4 }, bb)
		TweenService:Create(bb, TweenInfo.new(0.7), { StudsOffset = Vector3.new(0, 4.5, 0) }):Play()
		TweenService:Create(lbl, TweenInfo.new(0.7), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		Debris:AddItem(bb, 0.8)
	end
end

local function updateHitFx()
	if not (Flags.hitMarker or Flags.hitSound or Flags.hitParticles or Flags.hitDmg or Flags.hitLog) then
		if next(hitState) ~= nil then hitState = {} end; return
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= player then
			local char = plr.Character; local hum = getHumanoid(char)
			if hum then
				local st = hitState[plr]
				if st and st.char == char then
					if hum.Health < st.hp - 0.01 and isEnemy(plr, Flags.hitTeam) then triggerHit(plr, char, st.hp - hum.Health, hum.Health <= 0, hum.Health) end
					st.hp = hum.Health
				else hitState[plr] = { char = char, hp = hum.Health } end
			end
		end
	end
end
track(Players.PlayerRemoving:Connect(function(plr) hitState[plr] = nil end))

local function updateMarker()
	local now = os.clock()
	if Flags.hitMarker and now < markerUntil then
		markerFrame.Visible = true
		local a = (markerUntil - now) / 0.3
		for _, l in ipairs(markerLines) do l.BackgroundTransparency = 1 - a; l.BackgroundColor3 = markerKill and RED or Color3.new(1, 1, 1) end
	else markerFrame.Visible = false end
end

local cc, bloom, atm, sun
local function updateGrading()
	if Flags.ccOn then if not cc then cc = new("ColorCorrectionEffect", { Name = "HVH_CC" }, Lighting) end; cc.Saturation = Flags.ccSat; cc.Contrast = Flags.ccContrast; cc.TintColor = Color3.fromHSV(Flags.ccHue / 360, Flags.ccTint, 1)
	elseif cc then cc:Destroy(); cc = nil end
	if Flags.bloomOn then if not bloom then bloom = new("BloomEffect", { Name = "HVH_Bloom", Size = 24, Threshold = 0.8 }, Lighting) end; bloom.Intensity = Flags.bloomInt
	elseif bloom then bloom:Destroy(); bloom = nil end
	if Flags.atmOn then if not atm then atm = new("Atmosphere", { Name = "HVH_Atmosphere" }, Lighting) end; atm.Density = Flags.atmDensity; atm.Haze = Flags.atmHaze; atm.Color = Color3.fromHSV(Flags.atmHue / 360, 0.5, 1)
	elseif atm then atm:Destroy(); atm = nil end
	if Flags.sunOn then if not sun then sun = new("SunRaysEffect", { Name = "HVH_SunRays", Spread = 0.6 }, Lighting) end; sun.Intensity = Flags.sunInt
	elseif sun then sun:Destroy(); sun = nil end
end

local function emitPuff(pos, color, count)
	local p = newEmitterPart(pos)
	local e = new("ParticleEmitter", { Texture = TEX_SMOKE, Lifetime = NumberRange.new(0.4, 0.8), Speed = NumberRange.new(1, 3), SpreadAngle = Vector2.new(70, 70), Acceleration = Vector3.new(0, 1, 0), Size = NumberSequence.new({ kp(0, 0.5), kp(1, 1.6) }), Transparency = NumberSequence.new({ kp(0, 0.5), kp(1, 1) }), Rotation = NumberRange.new(0, 360), Color = ColorSequence.new(color), Rate = 0 }, p)
	e:Emit(count); Debris:AddItem(p, 1.2)
end
local function feetPosition(hum, root) return Vector3.new(root.Position.X, root.Position.Y - (hum.HipHeight + root.Size.Y / 2) + 0.1, root.Position.Z) end
local lastStepPos
local function updateStepFx()
	local char = player.Character; local hum = getHumanoid(char); local root = getRoot(char)
	if not (hum and root) then lastStepPos = nil; return end
	local moving = hum.FloorMaterial ~= Enum.Material.Air and hum.MoveDirection.Magnitude > 0.1
	if Flags.stepFx and moving then
		local feet = feetPosition(hum, root)
		if not lastStepPos or (feet - lastStepPos).Magnitude > 3.5 then emitPuff(feet, fxColor(), 5); lastStepPos = feet end
	else lastStepPos = nil end
end
local lastLandState
local function updateLandFx()
	local char = player.Character; local hum = getHumanoid(char); local root = getRoot(char)
	if not (hum and root) then lastLandState = nil; return end
	local st = hum:GetState()
	if Flags.landFx and st == Enum.HumanoidStateType.Landed and lastLandState ~= Enum.HumanoidStateType.Landed then
		local feet = feetPosition(hum, root); emitPuff(feet, fxColor(), 14); spawnRing(feet, 6)
	end
	lastLandState = st
end

local orbs = {}
local function destroyOrbs() for i = #orbs, 1, -1 do orbs[i]:Destroy(); orbs[i] = nil end end
local function updateOrbs()
	local root = getRoot(player.Character)
	if Flags.orbsOn and root then
		local want = Flags.orbCount
		while #orbs < want do
			local orb = new("Part", { Shape = Enum.PartType.Ball, Material = Enum.Material.Neon, Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false, Size = Vector3.new(0.5, 0.5, 0.5) }, workspace)
			new("ParticleEmitter", { Texture = TEX_SPARK, Lifetime = NumberRange.new(0.4, 0.7), Speed = NumberRange.new(0, 0.5), Size = NumberSequence.new({ kp(0, 0.4), kp(1, 0) }), Transparency = NumberSequence.new({ kp(0, 0.2), kp(1, 1) }), LightEmission = 1, Rate = 15 }, orb)
			orbs[#orbs + 1] = orb
		end
		while #orbs > want do orbs[#orbs]:Destroy(); orbs[#orbs] = nil end
		local t = os.clock() * Flags.orbSpeed; local r = Flags.orbRadius; local c = fxColor()
		for i, orb in ipairs(orbs) do
			local a = t + (i - 1) * (2 * math.pi / want)
			orb.Position = root.Position + Vector3.new(math.cos(a) * r, math.sin(a * 0.5) * 1.2, math.sin(a) * r)
			orb.Color = c; local e = orb:FindFirstChildOfClass("ParticleEmitter"); if e then e.Color = ColorSequence.new(c) end
		end
	elseif #orbs > 0 then destroyOrbs() end
end

local rainbowTimer = 0
local function updateEffects(cam, dt)
	updateSelfChams(); updateAura(); updateTrail(); updateJumpCircles(); updateAmbient(cam)
	updateHitFx(); updateMarker(); updateGrading(); updateStepFx(); updateLandFx(); updateOrbs()
	if Flags.rainbowAccent then
		rainbowTimer = rainbowTimer + dt
		if rainbowTimer > 0.05 then rainbowTimer = 0; setAccent(Color3.fromHSV((os.clock() * 0.15) % 1, 0.8, 1)) end
	end
end

--========================================================
-- RADAR 2D
--========================================================
local radarFrame = new("Frame", { BackgroundColor3 = Theme.bg, BackgroundTransparency = 0.25, BorderSizePixel = 0, Visible = false }, gui)
new("UICorner", { CornerRadius = UDim.new(1, 0) }, radarFrame)
local radarStroke = new("UIStroke", { Thickness = 2 }, radarFrame); reg(radarStroke, "Color")
new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, -8, 0, 1), BackgroundColor3 = Theme.line, BorderSizePixel = 0 }, radarFrame)
new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(0, 1, 1, -8), BackgroundColor3 = Theme.line, BorderSizePixel = 0 }, radarFrame)
local radarSelf = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(6, 6), BorderSizePixel = 0 }, radarFrame)
new("UICorner", { CornerRadius = UDim.new(1, 0) }, radarSelf); reg(radarSelf, "BackgroundColor3")
local radarDots = {}
local radarAnchors = {
	["Bottom left"] = { Vector2.new(0, 1), UDim2.new(0, 20, 1, -20) }, ["Bottom right"] = { Vector2.new(1, 1), UDim2.new(1, -20, 1, -20) },
	["Top right"] = { Vector2.new(1, 0), UDim2.new(1, -20, 0, 50) }, ["Left middle"] = { Vector2.new(0, 0.5), UDim2.new(0, 20, 0.5, 0) },
}
local function updateRadar(cam)
	if not Flags.radarOn or not cam then radarFrame.Visible = false; return end
	radarFrame.Visible = true
	local size = Flags.radarSize; radarFrame.Size = UDim2.fromOffset(size, size)
	local a = radarAnchors[Flags.radarPos] or radarAnchors["Bottom left"]
	radarFrame.AnchorPoint = a[1]; radarFrame.Position = a[2]
	local myRoot = getRoot(player.Character); local origin = myRoot and myRoot.Position or cam.CFrame.Position
	local look = cam.CFrame.LookVector; local yaw = math.atan2(-look.X, -look.Z)
	local camCF = CFrame.new(origin) * CFrame.Angles(0, yaw, 0); local half = size / 2 - 4; local used = 0
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= player and isEnemy(plr, Flags.radarTeam) then
			local char = plr.Character; local hum = getHumanoid(char); local root = getRoot(char)
			if hum and root and hum.Health > 0 then
				local rel = camCF:PointToObjectSpace(root.Position)
				local v = Vector2.new(rel.X, rel.Z) / Flags.radarRange * half
				if v.Magnitude > half then v = v.Unit * half end
				used = used + 1
				local dot = radarDots[used]
				if not dot then dot = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(6, 6), BorderSizePixel = 0 }, radarFrame); new("UICorner", { CornerRadius = UDim.new(1, 0) }, dot); radarDots[used] = dot end
				dot.Visible = true; dot.Position = UDim2.new(0.5, v.X, 0.5, v.Y); dot.BackgroundColor3 = espColorFor(plr)
			end
		end
	end
	for i = used + 1, #radarDots do radarDots[i].Visible = false end
end

--========================================================
-- EXTRAS
--========================================================
do
	local RED_C = Color3.fromRGB(255, 60, 60)
	local logHolder = new("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 70), Size = UDim2.fromOffset(320, 120), BackgroundTransparency = 1 }, gui)
	new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Center }, logHolder)
	local logEntries, logCounter = {}, 0
	function X.log(text, color)
		if not Flags.hitLog then return end
		logCounter = logCounter + 1
		local lbl = new("TextLabel", { Size = UDim2.fromOffset(320, 16), BackgroundTransparency = 1, Text = text, TextColor3 = color, Font = Enum.Font.GothamBold, TextSize = 13, TextStrokeTransparency = 0.4, LayoutOrder = logCounter }, logHolder)
		table.insert(logEntries, { lbl = lbl, t = os.clock() })
		while #logEntries > 6 do logEntries[1].lbl:Destroy(); table.remove(logEntries, 1) end
	end
	local function updateLog()
		local now = os.clock()
		for i = #logEntries, 1, -1 do
			local e = logEntries[i]; local age = now - e.t
			if age > 4.5 then e.lbl:Destroy(); table.remove(logEntries, i)
			elseif age > 3.5 then local a = age - 3.5; e.lbl.TextTransparency = a; e.lbl.TextStrokeTransparency = 0.4 + a * 0.6 end
		end
	end

	local hurtFrame = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(255, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false, ZIndex = 0 }, gui)
	local lastHp, hurtUntil = nil, 0
	local function updateHurt()
		local hum = getHumanoid(player.Character)
		if hum then if lastHp and hum.Health < lastHp - 0.5 and Flags.hurtFlash then hurtUntil = os.clock() + 0.4 end; lastHp = hum.Health else lastHp = nil end
		local now = os.clock()
		if Flags.hurtFlash and now < hurtUntil then hurtFrame.Visible = true; hurtFrame.BackgroundTransparency = 1 - 0.35 * ((hurtUntil - now) / 0.4) else hurtFrame.Visible = false end
	end

	local infoLabel = new("TextLabel", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(160, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = Theme.bg, BackgroundTransparency = 0.2, BorderSizePixel = 0, TextColor3 = Theme.text, Font = Enum.Font.Gotham, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, Visible = false }, gui)
	infoLabel.TextYAlignment = Enum.TextYAlignment.Top; stroke(infoLabel)
	new("UIPadding", { PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6), PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, infoLabel)

	local velLabel = new("TextLabel", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 0.88, 0), Size = UDim2.fromOffset(160, 24), BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 20, TextStrokeTransparency = 0.4, TextColor3 = Color3.new(1, 1, 1), Visible = false }, gui)
	local velBack = new("Frame", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0.88, 2), Size = UDim2.fromOffset(120, 4), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.4, BorderSizePixel = 0, Visible = false }, gui)
	local velFill = new("Frame", { Size = UDim2.fromScale(0, 1), BorderSizePixel = 0 }, velBack); reg(velFill, "BackgroundColor3")

	local infoTimer = 0
	local function updateHud(dt)
		local char = player.Character; local hum = getHumanoid(char); local root = getRoot(char)
		velLabel.Visible = Flags.velOn; velBack.Visible = Flags.velOn
		if Flags.velOn and root then
			local v = root.AssemblyLinearVelocity; local speed = Vector3.new(v.X, 0, v.Z).Magnitude
			velLabel.Text = tostring(math.floor(speed + 0.5)); velLabel.TextColor3 = Color3.new(1, 1, 1):Lerp(accent, math.clamp(speed / 80, 0, 1)); velFill.Size = UDim2.fromScale(math.clamp(speed / 150, 0, 1), 1)
		end
		infoLabel.Visible = Flags.infoOn; infoTimer = infoTimer + dt
		if Flags.infoOn and infoTimer > 0.2 then
			infoTimer = 0; local lines = {}
			if hum then lines[#lines + 1] = string.format("HP: %d / %d", math.floor(hum.Health), math.floor(hum.MaxHealth)) end
			if root then local v = root.AssemblyLinearVelocity; lines[#lines + 1] = string.format("Speed: %.1f", Vector3.new(v.X, 0, v.Z).Magnitude); local p = root.Position; lines[#lines + 1] = string.format("Pos: %d, %d, %d", p.X, p.Y, p.Z) end
			lines[#lines + 1] = string.format("Ping: %d ms", math.floor(player:GetNetworkPing() * 1000))
			lines[#lines + 1] = string.format("FPS: %d", math.floor(fps))
			lines[#lines + 1] = string.format("Players: %d", #Players:GetPlayers())
			infoLabel.Text = table.concat(lines, "\n")
		end
	end

	function X.soundRing(pos, color)
		local ring = new("Part", { Shape = Enum.PartType.Cylinder, Material = Enum.Material.Neon, Color = color, Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false, Transparency = 0.3, Size = Vector3.new(0.15, 1, 1), CFrame = CFrame.new(pos) * CFrame.Angles(0, 0, math.pi / 2) }, workspace)
		local hl = new("Highlight", { Adornee = ring, DepthMode = Enum.HighlightDepthMode.AlwaysOnTop, FillColor = color, OutlineTransparency = 1, FillTransparency = 0.4 }, ring)
		TweenService:Create(ring, TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = Vector3.new(0.15, 8, 8), Transparency = 1 }):Play()
		TweenService:Create(hl, TweenInfo.new(0.8), { FillTransparency = 1 }):Play(); Debris:AddItem(ring, 0.9)
	end

	local stepPrev = {}
	local function updateFootsteps()
		if not Flags.espFootsteps then if next(stepPrev) ~= nil then stepPrev = {} end; return end
		local myRoot = getRoot(player.Character)
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= player and isEnemy(plr, Flags.espTeam) then
				local char = plr.Character; local hum = getHumanoid(char); local root = getRoot(char)
				if hum and root and hum.Health > 0 then
					local v = root.AssemblyLinearVelocity; local horiz = Vector3.new(v.X, 0, v.Z).Magnitude
					if horiz > 6 and math.abs(v.Y) < 8 and (not myRoot or (myRoot.Position - root.Position).Magnitude <= Flags.espMaxDist) then
						local feet = feetPosition(hum, root); local prev = stepPrev[plr]
						if not prev or (feet - prev).Magnitude > 7 then stepPrev[plr] = feet; X.soundRing(feet, espColorFor(plr)) end
					else stepPrev[plr] = nil end
				end
			end
		end
	end

	local fc = { active = false, pitch = 0, yaw = 0, pos = Vector3.new(0, 0, 0) }
	function X.freecamActive() return fc.active end
	local function setControls(enabled)
		pcall(function() local ps = player:FindFirstChild("PlayerScripts"); local mod = ps and ps:FindFirstChild("PlayerModule"); if mod then local controls = require(mod):GetControls(); if enabled then controls:Enable() else controls:Disable() end end end)
	end
	local function updateFreecam(cam, dt)
		if Flags.freecamOn and cam then
			if not fc.active then fc.active = true; local rx, ry = cam.CFrame:ToOrientation(); fc.pitch, fc.yaw = rx, ry; fc.pos = cam.CFrame.Position; cam.CameraType = Enum.CameraType.Scriptable; setControls(false) end
			if UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then UIS.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition; local d = UIS:GetMouseDelta(); fc.yaw = fc.yaw - math.rad(d.X * 0.25); fc.pitch = math.clamp(fc.pitch - math.rad(d.Y * 0.25), -1.5, 1.5) else UIS.MouseBehavior = Enum.MouseBehavior.Default end
			local rot = CFrame.fromOrientation(fc.pitch, fc.yaw, 0); local move = Vector3.new(0, 0, 0)
			if UIS:IsKeyDown(Enum.KeyCode.W) then move = move + rot.LookVector end; if UIS:IsKeyDown(Enum.KeyCode.S) then move = move - rot.LookVector end
			if UIS:IsKeyDown(Enum.KeyCode.D) then move = move + rot.RightVector end; if UIS:IsKeyDown(Enum.KeyCode.A) then move = move - rot.RightVector end
			if UIS:IsKeyDown(Enum.KeyCode.E) then move = move + Vector3.new(0, 1, 0) end; if UIS:IsKeyDown(Enum.KeyCode.Q) then move = move - Vector3.new(0, 1, 0) end
			local mul = UIS:IsKeyDown(Enum.KeyCode.LeftShift) and 3 or 1
			if move.Magnitude > 0 then fc.pos = fc.pos + move.Unit * Flags.freecamSpeed * mul * dt end
			cam.CFrame = CFrame.new(fc.pos) * rot
		elseif fc.active then
			fc.active = false; UIS.MouseBehavior = Enum.MouseBehavior.Default
			if cam then cam.CameraType = Enum.CameraType.Custom; local hum = getHumanoid(player.Character); if hum then cam.CameraSubject = hum end end
			setControls(true)
		end
	end

	local zoomOrig
	local function updateThird()
		if Flags.thirdOn then
			if not zoomOrig then zoomOrig = { min = player.CameraMinZoomDistance, max = player.CameraMaxZoomDistance } end
			local d = Flags.thirdDist
			if player.CameraMaxZoomDistance ~= d or player.CameraMinZoomDistance ~= d then
				pcall(function() player.CameraMinZoomDistance = 0.5; player.CameraMaxZoomDistance = d; player.CameraMinZoomDistance = d end)
			end
		elseif zoomOrig then
			pcall(function() player.CameraMaxZoomDistance = zoomOrig.max; player.CameraMinZoomDistance = zoomOrig.min end); zoomOrig = nil
		end
	end

	local dof
	local function updateLightingExtras()
		setProp(Lighting, "exposure", "ExposureCompensation", Flags.exposureOn, Flags.exposureVal)
		if Flags.dofOn then if not dof then dof = new("DepthOfFieldEffect", { Name = "HVH_DOF", NearIntensity = 0 }, Lighting) end; dof.FocusDistance = Flags.dofFocus; dof.InFocusRadius = Flags.dofRadius; dof.FarIntensity = Flags.dofFar
		elseif dof then dof:Destroy(); dof = nil end
	end

	local aimLine = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), BorderSizePixel = 0, Visible = false }, lineFolder)
	local aimHl
	local function updateAimTarget(cam)
		local part = aimCurrent
		if Flags.aimShowLine and part and cam then local p, vis = projectPos(cam, part.Position); if vis then setLine(aimLine, UIS:GetMouseLocation(), p, accent, 1.5) else aimLine.Visible = false end else aimLine.Visible = false end
		local char = part and part.Parent
		if Flags.aimTargetHl and char then if not aimHl then aimHl = new("Highlight", { FillTransparency = 1, OutlineTransparency = 0, DepthMode = Enum.HighlightDepthMode.AlwaysOnTop }, espFolder) end; aimHl.Adornee = char; aimHl.OutlineColor = accent
		elseif aimHl then aimHl:Destroy(); aimHl = nil end
	end

	track(Players.PlayerRemoving:Connect(function(p) ignored[p] = nil; stepPrev[p] = nil end))

	function X.update(cam, dt)
		updateLog(); updateHurt(); updateHud(dt); updateFootsteps(); updateFreecam(cam, dt); updateThird(); updateLightingExtras(); updateAimTarget(cam)
		if X.vehRender then X.vehRender(cam, dt) end
		X.logsUpdate(dt); X.skyUpdate(); X.staffUpdate(dt); X.hitboxUpdate(); X.aaUpdate()
	end
	X.RED = RED_C
end

--========================================================
-- VEHICLES
--========================================================
do
	local grabRemote = nil
	local function getGrabRemote() if not grabRemote or not grabRemote.Parent then grabRemote = ReplicatedStorage:FindFirstChild("HVHGrabRemote") end; return grabRemote end
	local function getSeat() local hum = getHumanoid(player.Character); local seat = hum and hum.SeatPart; if seat then return seat, (seat.AssemblyRootPart or seat) end; return nil, nil end
	local function isPlayerPart(part) local m = part; while m and m ~= workspace do if m:IsA("Model") and Players:GetPlayerFromCharacter(m) then return true end; m = m.Parent end; return false end
	local function occupiedByOthers(root) local myHum = getHumanoid(player.Character); for _, p in ipairs(root:GetConnectedParts(true)) do if (p:IsA("Seat") or p:IsA("VehicleSeat")) and p.Occupant and p.Occupant ~= myHum then return true end end; return false end

	local lastFlip = 0
	function X.flipCar()
		local seat, root = getSeat(); if not seat then return false end
		local up = seat.CFrame.UpVector; local axis = up:Cross(Vector3.new(0, 1, 0)); local ang = math.acos(math.clamp(up.Y, -1, 1))
		if axis.Magnitude < 1e-3 then axis = seat.CFrame.LookVector end
		root.AssemblyAngularVelocity = Vector3.zero; root.AssemblyLinearVelocity = Vector3.zero
		root.CFrame = CFrame.new(root.Position + Vector3.new(0, 4, 0)) * CFrame.fromAxisAngle(axis.Unit, ang) * root.CFrame.Rotation
		return true
	end

	local vehCache, vehList, scanTimer = {}, {}, 99
	function X.scanVehicles() local list = {}; for _, d in ipairs(workspace:GetDescendants()) do if d:IsA("VehicleSeat") then list[#list + 1] = d end end; vehList = list; return list end
	local function clearVeh(seat) local c = vehCache[seat]; if c then c.hl:Destroy(); c.bb:Destroy(); vehCache[seat] = nil end end
	local function updateVehEsp(dt)
		if not Flags.vehEsp then for seat in pairs(vehCache) do clearVeh(seat) end; return end
		scanTimer = scanTimer + dt; if scanTimer > 5 then scanTimer = 0; X.scanVehicles() end
		local myRoot = getRoot(player.Character); local alive = {}
		for _, seat in ipairs(vehList) do
			if seat.Parent then
				alive[seat] = true; local dist = myRoot and (myRoot.Position - seat.Position).Magnitude or 0; local c = vehCache[seat]
				if dist <= Flags.vehEspDist then
					if not c then
						local model = seat:FindFirstAncestorOfClass("Model") or seat
						local hl = new("Highlight", { Adornee = model, DepthMode = Enum.HighlightDepthMode.AlwaysOnTop, FillTransparency = 0.6 }, espFolder)
						local bb = new("BillboardGui", { Adornee = seat, Size = UDim2.fromOffset(160, 20), StudsOffset = Vector3.new(0, 4, 0), AlwaysOnTop = true }, espFolder)
						local lbl = new("TextLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 13, TextStrokeTransparency = 0.4 }, bb)
						c = { hl = hl, bb = bb, lbl = lbl }; vehCache[seat] = c
					end
					local occupied = seat.Occupant ~= nil; local col = occupied and Color3.fromRGB(255, 80, 80) or Color3.fromRGB(80, 255, 120)
					c.hl.FillColor = col; c.hl.OutlineColor = col; c.lbl.TextColor3 = col; c.lbl.Text = (occupied and "Vehicle (occupied) " or "Vehicle ") .. math.floor(dist) .. " st"
				elseif c then clearVeh(seat) end
			end
		end
		for seat in pairs(vehCache) do if not alive[seat] then clearVeh(seat) end end
	end
	function X.enterNearest()
		local myRoot = getRoot(player.Character); if not myRoot then return false, "no character" end
		X.scanVehicles(); local best, bestD = nil, nil
		for _, seat in ipairs(vehList) do if seat.Occupant == nil and not seat.Disabled then local d = (seat.Position - myRoot.Position).Magnitude; if not bestD or d < bestD then best, bestD = seat, d end end end
		if best then myRoot.CFrame = best.CFrame + Vector3.new(0, 2, 0); return true, math.floor(bestD) end
		return false, "no free vehicle seat found"
	end

	local flameAtt, flameEm, flameSeat
	local function updateFlames(seat, active)
		if Flags.carFlames and seat then
			if not flameEm or flameSeat ~= seat or not flameEm.Parent then
				if flameAtt then flameAtt:Destroy() end
				flameSeat = seat; flameAtt = new("Attachment", { CFrame = CFrame.new(0, 0, 4) * CFrame.Angles(math.pi / 2, 0, 0) }, seat)
				flameEm = new("ParticleEmitter", { Texture = TEX_FIRE, Lifetime = NumberRange.new(0.25, 0.5), Speed = NumberRange.new(12, 20), SpreadAngle = Vector2.new(8, 8), Size = NumberSequence.new({ kp(0, 1.2), kp(1, 0) }), Transparency = NumberSequence.new({ kp(0, 0), kp(1, 1) }), LightEmission = 1, Rate = 80, Color = ColorSequence.new(Color3.fromRGB(255, 150, 40), Color3.fromRGB(255, 40, 20)), Enabled = false }, flameAtt)
			end
			flameEm.Enabled = active
		elseif flameAtt then flameAtt:Destroy(); flameAtt, flameEm, flameSeat = nil, nil, nil end
	end

	local vsLast = nil
	local function updateSeatOverrides(seat)
		local isVS = seat ~= nil and seat:IsA("VehicleSeat"); local on = Flags.vsOn and isVS
		if vsLast and vsLast ~= seat and vsLast.Parent then setProp(vsLast, "vsMax", "MaxSpeed", false, 0); setProp(vsLast, "vsTorque", "Torque", false, 0); setProp(vsLast, "vsTurn", "TurnSpeed", false, 0); vsLast = nil end
		local target = on and seat or vsLast
		if target and target.Parent then setProp(target, "vsMax", "MaxSpeed", on, Flags.vsMax); setProp(target, "vsTorque", "Torque", on, Flags.vsTorque); setProp(target, "vsTurn", "TurnSpeed", on, Flags.vsTurn) end
		vsLast = on and seat or nil
	end

	local grab = nil
	local grabLine = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), BorderSizePixel = 0, Visible = false }, lineFolder)
	local function grabRelease() if grab then local r = getGrabRemote(); if r then r:FireServer("release", grab.root) end; if grab.hl then grab.hl:Destroy() end; grab = nil end; grabLine.Visible = false end
	local function grabStart()
		local cam = workspace.CurrentCamera; if not cam then return end
		local m = UIS:GetMouseLocation(); local ray = cam:ViewportPointToRay(m.X, m.Y)
		rayParams.FilterDescendantsInstances = { player.Character }; local res = workspace:Raycast(ray.Origin, ray.Direction * Flags.grabRange, rayParams)
		if not (res and res.Instance:IsA("BasePart")) then return end
		local part = res.Instance; local root = part.AssemblyRootPart or part
		if root.Anchored then notify("Can't grab: anchored part"); return end
		if isPlayerPart(part) then notify("Can't grab players"); return end
		if occupiedByOthers(root) then notify("Can't grab: vehicle is occupied"); return end
		local r = getGrabRemote(); if r then r:FireServer("own", root) end
		local hl = new("Highlight", { Adornee = root:FindFirstAncestorOfClass("Model") or root, FillTransparency = 1, OutlineTransparency = 0, DepthMode = Enum.HighlightDepthMode.AlwaysOnTop }, espFolder)
		grab = { root = root, dist = math.clamp((res.Position - ray.Origin).Magnitude, 5, Flags.grabRange), offset = root.CFrame:PointToObjectSpace(res.Position), hl = hl }
	end
	local function grabThrow() local cam = workspace.CurrentCamera; if grab and cam then grab.root.AssemblyLinearVelocity = cam.CFrame.LookVector * Flags.throwForce; grabRelease() end end
	local function grabHeartbeat()
		if not grab then return end; local cam = workspace.CurrentCamera
		if not (Flags.grabOn and cam and grab.root.Parent and isBindDown(Flags.grabKey)) then grabRelease(); return end
		local target = cam.CFrame.Position + cam.CFrame.LookVector * grab.dist
		local desired = target - grab.root.CFrame:VectorToWorldSpace(grab.offset)
		local vel = (desired - grab.root.Position) * Flags.grabPower
		if vel.Magnitude > 300 then vel = vel.Unit * 300 end
		grab.root.AssemblyLinearVelocity = vel; grab.root.AssemblyAngularVelocity = grab.root.AssemblyAngularVelocity * 0.8
	end
	track(UIS.InputChanged:Connect(function(input) if grab and input.UserInputType == Enum.UserInputType.MouseWheel then grab.dist = math.clamp(grab.dist + input.Position.Z * 4, 5, Flags.grabRange) end end))

	local flingSaved = nil
	local function flingPaused()
		if not Flags.flingGuard then return false end; local myRoot = getRoot(player.Character); if not myRoot then return true end
		for plr in pairs(ignored) do local r = getRoot(plr.Character); if r and (r.Position - myRoot.Position).Magnitude < 12 then return true end end; return false
	end
	local function flingHeartbeat()
		local root = getRoot(player.Character)
		if Flags.flingOn and root and not flingPaused() then local v = root.AssemblyLinearVelocity; flingSaved = v; root.AssemblyLinearVelocity = v * Flags.flingPower + Vector3.new(0, Flags.flingPower, 0) else flingSaved = nil end
	end
	function X.flingRender() local root = getRoot(player.Character); if flingSaved and root then root.AssemblyLinearVelocity = flingSaved end end
	function X.flingStepped() local root = getRoot(player.Character); if flingSaved and root then root.AssemblyLinearVelocity = flingSaved + Vector3.new(0, 0.1, 0); flingSaved = nil end end

	function X.vehHeartbeat(dt)
		local cam = workspace.CurrentCamera; local seat, root = getSeat(); updateSeatOverrides(seat); local nitroActive = false
		if seat and cam then
			if Flags.carAntiFlip and not Flags.carFly and seat.CFrame.UpVector.Y < 0.2 and os.clock() - lastFlip > 1.5 then lastFlip = os.clock(); X.flipCar() end
			if Flags.carFly then
				local dir = Vector3.zero
				if UIS:IsKeyDown(Enum.KeyCode.W) then dir = dir + cam.CFrame.LookVector end; if UIS:IsKeyDown(Enum.KeyCode.S) then dir = dir - cam.CFrame.LookVector end
				if UIS:IsKeyDown(Enum.KeyCode.D) then dir = dir + cam.CFrame.RightVector end; if UIS:IsKeyDown(Enum.KeyCode.A) then dir = dir - cam.CFrame.RightVector end
				if UIS:IsKeyDown(Enum.KeyCode.Space) then dir = dir + Vector3.new(0, 1, 0) end; if UIS:IsKeyDown(Enum.KeyCode.LeftControl) then dir = dir - Vector3.new(0, 1, 0) end
				if dir.Magnitude > 0 then dir = dir.Unit end
				root.AssemblyLinearVelocity = dir * Flags.carFlySpeed; root.AssemblyAngularVelocity = Vector3.zero
				local newRot = root.CFrame.Rotation; local up = seat.CFrame.UpVector; local axis = up:Cross(Vector3.new(0, 1, 0))
				if axis.Magnitude > 1e-3 then local ang = math.acos(math.clamp(up.Y, -1, 1)); newRot = CFrame.fromAxisAngle(axis.Unit, ang * 0.2) * newRot end
				if Flags.carFaceCam then
					local look = cam.CFrame.LookVector; local camYaw = math.atan2(-look.X, -look.Z); local sl = seat.CFrame.LookVector; local seatYaw = math.atan2(-sl.X, -sl.Z)
					local d = (camYaw - seatYaw + math.pi) % (2 * math.pi) - math.pi; newRot = CFrame.Angles(0, d * 0.15, 0) * newRot
				end
				root.CFrame = CFrame.new(root.Position) * newRot
			end
			if Flags.carNitro and isBindDown(Flags.carNitroKey) then nitroActive = true; local v = root.AssemblyLinearVelocity + seat.CFrame.LookVector * Flags.nitroAccel * dt; if v.Magnitude > Flags.nitroMax then v = v.Unit * Flags.nitroMax end; root.AssemblyLinearVelocity = v end
			if isBindDown(Flags.carBrakeKey) then root.AssemblyLinearVelocity = root.AssemblyLinearVelocity * (1 - math.clamp(dt * 8, 0, 1)) end
		end
		updateFlames(seat, nitroActive); grabHeartbeat(); flingHeartbeat()
	end
	function X.vehRender(cam, dt)
		updateVehEsp(dt)
		if grab and Flags.grabBeam and cam then local p, vis = projectPos(cam, grab.root.Position); if vis then setLine(grabLine, UIS:GetMouseLocation(), p, accent, 1.5) else grabLine.Visible = false end else grabLine.Visible = false end
		if grab and grab.hl then grab.hl.OutlineColor = accent end
	end
	function X.input(input)
		if Flags.grabOn and not grab and matchesBind(input, Flags.grabKey) then grabStart() end
		if grab and matchesBind(input, Flags.throwKey) then grabThrow() end
		if matchesBind(input, Flags.carJumpKey) then local seat, root = getSeat(); if seat then root.AssemblyLinearVelocity = root.AssemblyLinearVelocity + Vector3.new(0, Flags.carJump, 0) end end
	end
	function X.teleportVehicle(pos) local seat = getSeat(); if not seat then return false end; local model = seat:FindFirstAncestorOfClass("Model"); if model then model:PivotTo(CFrame.new(pos) * model:GetPivot().Rotation); return true end; return false end
end

--========================================================
-- LOGI
--========================================================
do
	local feedHolder = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0.6, 0), Size = UDim2.fromOffset(320, 170), BackgroundTransparency = 1 }, gui)
	new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Right }, feedHolder)
	local feedEntries, feedCounter = {}, 0
	local function feedAdd(text, color)
		feedCounter = feedCounter + 1
		local lbl = new("TextLabel", { Size = UDim2.fromOffset(320, 16), BackgroundTransparency = 1, Text = text, TextColor3 = color, Font = Enum.Font.GothamBold, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Right, TextStrokeTransparency = 0.4, LayoutOrder = feedCounter }, feedHolder)
		table.insert(feedEntries, { lbl = lbl, t = os.clock() })
		while #feedEntries > (Flags.feedLines or 6) do feedEntries[1].lbl:Destroy(); table.remove(feedEntries, 1) end
	end
	X.feedAdd = feedAdd
	function X.clearFeed() for _, e in ipairs(feedEntries) do e.lbl:Destroy() end; feedEntries = {} end
	local function updateFeed()
		local now = os.clock()
		for i = #feedEntries, 1, -1 do local e = feedEntries[i]; local age = now - e.t; if age > 7.5 then e.lbl:Destroy(); table.remove(feedEntries, i) elseif age > 6 then local a = (age - 6) / 1.5; e.lbl.TextTransparency = a; e.lbl.TextStrokeTransparency = 0.4 + a * 0.6 end end
	end
	local function onDied(plr, hum)
		if not Flags.deathLog then return end
		local killer; local tag = hum:FindFirstChild("creator")
		if tag and tag:IsA("ObjectValue") and typeof(tag.Value) == "Instance" and tag.Value:IsA("Player") then killer = tag.Value end
		local text = (killer and killer ~= plr) and (killer.Name .. " killed " .. plr.Name) or (plr.Name .. " died")
		if killer and killer ~= plr and Flags.deathDist then local kr = getRoot(killer.Character); local vr = getRoot(hum.Parent); if kr and vr then text = text .. string.format(" (%d st)", math.floor((kr.Position - vr.Position).Magnitude)) end end
		local color = (plr == player) and Color3.fromRGB(255, 80, 80) or ((killer == player) and Color3.fromRGB(80, 255, 120) or Color3.new(1, 1, 1))
		feedAdd(text, color); if Flags.deathPrint then print("[deathlog] " .. text) end
	end
	local function hookPlayer(plr)
		local function onChar(char) local hum = char:WaitForChild("Humanoid", 5); if hum then hum.Died:Connect(function() onDied(plr, hum) end) end end
		track(plr.CharacterAdded:Connect(function(char) task.spawn(onChar, char) end)); if plr.Character then task.spawn(onChar, plr.Character) end
	end
	for _, plr in ipairs(Players:GetPlayers()) do hookPlayer(plr) end
	track(Players.PlayerAdded:Connect(function(plr) hookPlayer(plr); if Flags.joinLog then feedAdd(plr.Name .. " joined", Color3.fromRGB(150, 200, 255)) end end))
	track(Players.PlayerRemoving:Connect(function(plr) if Flags.joinLog then feedAdd(plr.Name .. " left", Color3.fromRGB(255, 170, 120)) end end))
	local infoRef, infoTimer = nil, 99
	function X.bindServerInfo(lbl) infoRef = lbl end
	function X.logsUpdate(dt)
		updateFeed(); infoTimer = infoTimer + dt
		if infoRef and infoTimer > 1 then infoTimer = 0; local t = workspace.DistributedGameTime; local job = (game.JobId ~= "") and string.sub(game.JobId, 1, 8) or "studio"; infoRef.Text = string.format("Place: %d\nJob: %s\nPlayers: %d / %d\nUptime: %02d:%02d", game.PlaceId, job, #Players:GetPlayers(), Players.MaxPlayers, math.floor(t / 60), math.floor(t % 60)) end
	end
end

--========================================================
-- SKYBOX
--========================================================
do
	local skyObj, hiddenSkies, boxRef, lastText = nil, {}, nil, nil
	function X.bindSkyUi(box) boxRef = box end
	local function createSky() return new("Sky", { Name = "HVH_Sky" }, Lighting) end
	local function readIds(text) local ids = {}; for n in tostring(text):gmatch("%d+") do ids[#ids + 1] = n end; if #ids == 1 then local one = ids[1]; ids = { one, one, one, one, one, one } end; return ids end
	function X.skyUpdate()
		if Flags.skyOn then
			if not skyObj then for _, c in ipairs(Lighting:GetChildren()) do if c:IsA("Sky") then hiddenSkies[#hiddenSkies + 1] = c end end; for _, s in ipairs(hiddenSkies) do s.Parent = nil end; skyObj = createSky(); lastText = nil end
			skyObj.StarCount = Flags.skyStars; skyObj.CelestialBodiesShown = not Flags.skyHideBodies; skyObj.SkyboxOrientation = Vector3.new(0, Flags.skyRot, 0)
			local text = boxRef and boxRef.Text or ""
			if text ~= lastText then local hadCustom = lastText ~= nil and lastText ~= ""; lastText = text; local ids = readIds(text); if #ids == 6 then local names = { "Bk", "Dn", "Ft", "Lf", "Rt", "Up" }; for i, n in ipairs(names) do skyObj["Skybox" .. n] = "rbxassetid://" .. ids[i] end elseif text == "" and hadCustom then skyObj:Destroy(); skyObj = createSky() end end
		elseif skyObj then skyObj:Destroy(); skyObj = nil; for _, s in ipairs(hiddenSkies) do s.Parent = Lighting end; hiddenSkies = {} end
	end
end

--========================================================
-- STAFF
--========================================================
do
	local gold = Color3.fromRGB(255, 215, 80); local extraIds, rankCache, fetching, alerted = {}, {}, {}, {}; local boxRef, labelRef, staffNow = nil, nil, {}
	local banner = new("TextLabel", { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 8), Size = UDim2.fromOffset(560, 18), BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 13, TextStrokeTransparency = 0.4, TextColor3 = gold, Text = "", Visible = false }, gui)
	function X.bindStaffUi(box, label) boxRef, labelRef = box, label end
	local teamNames = { admin = true, admins = true, staff = true, moderator = true, moderators = true, owner = true, mod = true }
	local attrNames = { "Admin", "IsAdmin", "Staff", "IsStaff", "Moderator", "IsModerator", "Mod" }
	local function groupId() if STAFF_GROUP_ID > 0 then return STAFF_GROUP_ID end; if game.CreatorType == Enum.CreatorType.Group and game.CreatorId > 0 then return game.CreatorId end; return 0 end
	local function fetchRank(plr, gid) if fetching[plr] then return end; local c = rankCache[plr]; if c and os.clock() - c.t < 120 then return end; fetching[plr] = true; task.spawn(function() local ok, r = pcall(function() return plr:GetRankInGroup(gid) end); if ok and type(r) == "number" then rankCache[plr] = { rank = r, t = os.clock() } end; fetching[plr] = nil end) end
	local function computeRole(plr)
		if game.CreatorType == Enum.CreatorType.User and game.CreatorId == plr.UserId then return "Owner" end
		if STAFF_USER_IDS[plr.UserId] or extraIds[plr.UserId] then return "Listed" end
		for _, a in ipairs(attrNames) do if plr:GetAttribute(a) == true then return "Attribute " .. a end end
		if plr.Team and teamNames[plr.Team.Name:lower()] then return "Team " .. plr.Team.Name end
		local c = rankCache[plr]; if c and c.rank >= Flags.staffMinRank and c.rank > 0 then return (c.rank == 255) and "Group owner" or ("Group rank " .. c.rank) end
		return nil
	end
	local timer = 99
	local function update(dt)
		timer = timer + dt; if timer < 1 then return end; timer = 0
		extraIds = {}; if boxRef then for n in boxRef.Text:gmatch("%d+") do extraIds[tonumber(n)] = true end end
		local gid = groupId(); local list = {}; staffNow = {}
		for _, plr in ipairs(Players:GetPlayers()) do
			if gid > 0 then fetchRank(plr, gid) end
			local role = computeRole(plr)
			if role then
				local entry = plr.Name .. " (" .. role .. ")"; list[#list + 1] = entry; staffNow[#staffNow + 1] = entry
				if not alerted[plr] then alerted[plr] = true; if Flags.staffAlert and plr ~= player then notify("Staff on server: " .. entry, 4); if X.feedAdd then X.feedAdd("STAFF: " .. entry, gold) end end end
			end
		end
		local text = (#list > 0) and table.concat(list, ", ") or "none"
		banner.Visible = Flags.staffList; banner.Text = "STAFF ONLINE: " .. text; if labelRef then labelRef.Text = "Staff online: " .. text end
	end
	function X.staffUpdate(dt) update(dt) end
	function X.staffRefresh() rankCache = {}; timer = 99 end
	function X.staffPrint() if #staffNow == 0 then print("[staff] none online") end; for _, e in ipairs(staffNow) do print("[staff] " .. e) end; return #staffNow end
	track(Players.PlayerRemoving:Connect(function(plr) rankCache[plr], fetching[plr], alerted[plr] = nil, nil, nil end))
end

--========================================================
-- HITBOX EXPANDER
--========================================================
do
	local originals = {}
	local function restore(part) local o = originals[part]; if o and part.Parent then part.Size = o.size; part.Transparency = o.transparency; part.CanCollide = o.canCollide end; originals[part] = nil end
	local function restoreAll() for part in pairs(originals) do restore(part) end end
	function X.hitboxUpdate()
		if not Flags.hbOn then if next(originals) ~= nil then restoreAll() end; return end
		local want, size = {}, Vector3.new(Flags.hbSize, Flags.hbSize, Flags.hbSize)
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= player and not ignored[plr] and isEnemy(plr, Flags.hbTeam) then
				local char = plr.Character; local hum = getHumanoid(char)
				if hum and hum.Health > 0 then
					local names = { "HumanoidRootPart" }; if Flags.hbPart == "Head" then names = { "Head" } elseif Flags.hbPart == "Both" then names = { "Head", "HumanoidRootPart" } end
					for _, n in ipairs(names) do
						local part = char:FindFirstChild(n)
						if part and part:IsA("BasePart") then
							want[part] = true
							if not originals[part] then originals[part] = { size = part.Size, transparency = part.Transparency, canCollide = part.CanCollide } end
							if part.Size ~= size then part.Size = size end; part.Transparency = Flags.hbTransparency; part.CanCollide = false
						end
					end
				end
			end
		end
		for part in pairs(originals) do if not want[part] then restore(part) end end
	end
end

--========================================================
-- ANTI-AIM
--========================================================
do
	local spin, sign, lastFlip, lastRandom, randomYaw, manual, TWO_PI = 0, 1, 0, 0, 0, "Back", math.pi * 2
	local function nearestEnemyRoot(root)
		local best, bestD = nil, math.huge
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= player and not ignored[plr] and isEnemy(plr, Flags.aaTeam) then
				local char = plr.Character; local hum = getHumanoid(char); local r = getRoot(char)
				if hum and r and hum.Health > 0 then local d = (r.Position - root.Position).Magnitude; if d < bestD then best, bestD = r, d end end
			end
		end
		return best, bestD
	end
	function X.aaShouldApply(hum, root)
		if hum.SeatPart then return false end
		if Flags.aaOnlyStanding and hum.MoveDirection.Magnitude > 0.1 then return false end
		if Flags.aaDisableAir and hum.FloorMaterial == Enum.Material.Air then return false end
		if Flags.aaOnlyEnemyNear then local _, d = nearestEnemyRoot(root); if not d or d > Flags.aaEnemyDist then return false end end
		return true
	end
	local function baseYaw(cam, root)
		if Flags.aaBase == "Nearest enemy" then local t = nearestEnemyRoot(root); if t then local d = t.Position - root.Position; return math.atan2(-d.X, -d.Z) end
		elseif Flags.aaBase == "World" then return 0 end
		local look = cam.CFrame.LookVector; return math.atan2(-look.X, -look.Z)
	end
	function X.aaYaw(dt, cam, root)
		local base = baseYaw(cam, root); local mode = Flags.spinMode; local off = math.rad(Flags.aaOffset); local range = math.rad(Flags.jitterRange); local now = os.clock()
		if mode == "Spin" then local dir = (Flags.aaSpinDir == "Left") and -1 or 1; spin = (spin + math.rad(Flags.spinSpeed) * dt * 60 * dir) % TWO_PI; return spin + off
		elseif mode == "Jitter" then if now - lastFlip >= 1 / Flags.aaJitterRate then lastFlip = now; sign = -sign end; return base + math.pi + off + range * sign
		elseif mode == "Sideways" then local side = (Flags.aaSideDir == "Left") and (math.pi / 2) or (-math.pi / 2); return base + side + off
		elseif mode == "Static" then return base + off
		elseif mode == "Random" then if now - lastRandom >= Flags.aaRandomInterval then lastRandom = now; randomYaw = (math.random() * 2 - 1) * math.pi end; return base + randomYaw + off
		elseif mode == "Sway" then return base + math.pi + off + math.sin(now * Flags.aaSwaySpeed) * range
		elseif mode == "Manual" then local dirs = { Left = math.pi / 2, Right = -math.pi / 2, Back = math.pi }; return base + (dirs[manual] or math.pi) + off end
		return base + math.pi + off
	end
	local pitchOsc = 0
	function X.aaPitch(dt)
		local mode = Flags.aaPitchMode; if mode == "Off" then return 0 end; local ang = math.rad(Flags.aaPitchAngle)
		if mode == "Down" then return -ang elseif mode == "Up" then return ang elseif mode == "Random" then return ang * ((math.random() < 0.5) and -1 or 1) end
		pitchOsc = pitchOsc + dt * Flags.aaPitchSpeed; return math.sin(pitchOsc) * ang
	end
	local leanObj, leanOriginal, leanWarned = nil, nil, false
	local function findLeanJoint(char)
		if not char then return nil end
		local lowerTorso = char:FindFirstChild("LowerTorso"); local waist = lowerTorso and lowerTorso:FindFirstChild("Waist")
		if waist and waist:IsA("Motor6D") then return waist end
		local torso = char:FindFirstChild("Torso"); local neck = torso and torso:FindFirstChild("Neck")
		if neck and neck:IsA("Motor6D") then return neck end
		return nil
	end
	local leanAnimBox, leanTrack, leanTrackId, leanTrackHum, animWarned = nil, nil, nil, nil, false
	function X.bindLeanAnimUi(box) leanAnimBox = box end
	local function stopLeanAnim() if leanTrack then pcall(function() leanTrack:Stop(0.2) end) end; leanTrack, leanTrackId, leanTrackHum = nil, nil, nil end
	local function playLeanAnim(hum, animId)
		if leanTrack and leanTrackHum == hum and leanTrackId == animId and leanTrack.IsPlaying then return true end; stopLeanAnim()
		local ok = pcall(function()
			local animator = hum:FindFirstChildOfClass("Animator") or Instance.new("Animator"); animator.Parent = hum
			local anim = Instance.new("Animation"); anim.AnimationId = "rbxassetid://" .. tostring(animId)
			local track = animator:LoadAnimation(anim); track.Looped = true; track.Priority = Enum.AnimationPriority.Action; track:Play(0.2)
			leanTrack, leanTrackId, leanTrackHum = track, animId, hum
		end)
		if not ok and not animWarned then animWarned = true; notify("Anti-aim pitch: nie udało się wczytać animacji (złe ID?)", 4) end
		return ok
	end
	function X.aaApplyLean(char, hum, on, pitchAngle)
		local animText = leanAnimBox and leanAnimBox.Text or ""; local animId = tonumber((animText or ""):match("%d+") or "")
		if on and animId and hum then
			if leanObj then if leanObj.Parent then leanObj.C0 = leanOriginal end; leanObj, leanOriginal = nil, nil end
			animWarned = false; playLeanAnim(hum, animId); return
		end
		if leanTrack then stopLeanAnim() end
		local joint = findLeanJoint(char); local valid = joint ~= nil
		if leanObj and (leanObj ~= joint or not on or not valid) then if leanObj.Parent then leanObj.C0 = leanOriginal end; leanObj, leanOriginal = nil, nil end
		if not (on and valid) then if on and not valid and not leanWarned then leanWarned = true; notify("Anti-aim pitch: nie znaleziono stawu Waist/Neck na tej postaci", 4) end; return end
		leanWarned = false
		if leanObj ~= joint then leanObj = joint; leanOriginal = joint.C0 end
		joint.C0 = leanOriginal * CFrame.Angles(pitchAngle, 0, 0)
	end
	local prevInput = X.input
	function X.input(input)
		if prevInput then prevInput(input) end
		if matchesBind(input, Flags.aaLeftKey) then manual = "Left" elseif matchesBind(input, Flags.aaRightKey) then manual = "Right" elseif matchesBind(input, Flags.aaBackKey) then manual = "Back" end
	end
	local indicator = new("TextLabel", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 0.82, 0), Size = UDim2.fromOffset(260, 18), BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 14, TextStrokeTransparency = 0.4, Visible = false }, gui); reg(indicator, "TextColor3")
	function X.aaUpdate()
		local show = Flags.spinOn and Flags.aaIndicator; indicator.Visible = show and true or false
		if show then local txt = "ANTI-AIM: " .. tostring(Flags.spinMode); if Flags.spinMode == "Manual" then txt = txt .. " [" .. manual .. "]" end; indicator.Text = txt end
	end
end

--========================================================
-- SKIN CHANGER
--========================================================
do
	local originalDesc, appliedId, labelRef, lastCall = nil, nil, nil, 0
	function X.bindSkinUi(label) labelRef = label end
	local function setLabel(text) if labelRef then labelRef.Text = text end end
	local function resolveUserId(text)
		text = (text or ""):gsub("^%s+", ""):gsub("%s+$", ""); if text == "" then return nil, "Type a UserId or username" end
		local n = tonumber(text); if n and n > 0 then return math.floor(n) end
		local ok, id = pcall(function() return Players:GetUserIdFromNameAsync(text) end); if ok and type(id) == "number" then return id end
		return nil, "Player not found"
	end
	function X.applySkin(text)
		local now = os.clock(); if now - lastCall < 1 then return false, "Wait a moment before trying again" end; lastCall = now
		local hum = getHumanoid(player.Character); if not hum then return false, "No character yet" end
		local userId, err = resolveUserId(text); if not userId then return false, err end
		local ok, desc = pcall(function() return Players:GetHumanoidDescriptionFromUserId(userId) end); if not ok or not desc then return false, "Couldn't load that avatar" end
		if not originalDesc then local ok2, cur = pcall(function() return hum:GetAppliedDescription() end); if ok2 then originalDesc = cur end end
		local ok3 = pcall(function() hum:ApplyDescription(desc) end); if not ok3 then return false, "Failed to apply the skin" end
		appliedId = userId; setLabel("Current: UserId " .. userId .. " (visible only to you)"); return true
	end
	function X.resetSkin() local hum = getHumanoid(player.Character); if hum and originalDesc then pcall(function() hum:ApplyDescription(originalDesc) end) end; appliedId = nil; setLabel("Current: your own avatar") end
	track(player.CharacterAdded:Connect(function(char)
		originalDesc = nil
		if Flags.skinPersist and appliedId then
			task.spawn(function() local hum = char:WaitForChild("Humanoid", 5); if hum then local ok, desc = pcall(function() return Players:GetHumanoidDescriptionFromUserId(appliedId) end); if ok and desc then pcall(function() hum:ApplyDescription(desc) end) end end end)
		else appliedId = nil end
	end))
end

--========================================================
-- TRIGGERBOT (z patcha v1, krok 9a)
--========================================================
do
	local VIM = game:GetService("VirtualInputManager")
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude

	local firstSeen, lastShot = nil, 0
	local torsoNames = {
		UpperTorso = true, LowerTorso = true, Torso = true, HumanoidRootPart = true,
	}

	local function click()
		local ok = pcall(function()
			mouse1click()
		end)
		if ok then
			return
		end
		pcall(function()
			local m = UIS:GetMouseLocation()
			VIM:SendMouseButtonEvent(m.X, m.Y, 0, true, game, 0)
			VIM:SendMouseButtonEvent(m.X, m.Y, 0, false, game, 0)
		end)
	end

	local function validTarget(cam)
		local loc = (UIS.MouseBehavior == Enum.MouseBehavior.LockCenter) and (cam.ViewportSize / 2) or UIS:GetMouseLocation()
		local ray = cam:ViewportPointToRay(loc.X, loc.Y)
		params.FilterDescendantsInstances = { player.Character }
		local res = workspace:Raycast(ray.Origin, ray.Direction * Flags.trigDist, params)
		if not res then
			return false
		end

		local hit = res.Instance
		local model = hit:FindFirstAncestorOfClass("Model")
		local hum = getHumanoid(model)
		if not hum or hum.Health <= 0 then
			return false
		end

		local plr = Players:GetPlayerFromCharacter(model)
		if plr then
			if plr == player or ignored[plr] or not isEnemy(plr, Flags.trigTeam) then
				return false
			end
		elseif not Flags.trigNpc then
			return false
		end

		local box = Flags.trigHitbox
		if box == "Head" and hit.Name ~= "Head" then
			return false
		elseif box == "Torso" and not torsoNames[hit.Name] then
			return false
		end
		return true
	end

	function X.triggerUpdate()
		if not Flags.trigOn or main.Visible or X.freecamActive() then
			firstSeen = nil
			return
		end
		if Flags.trigMode == "Hold" and not isBindDown(Flags.trigKey) then
			firstSeen = nil
			return
		end
		if Flags.trigTool and not (player.Character and player.Character:FindFirstChildOfClass("Tool")) then
			firstSeen = nil
			return
		end

		local cam = workspace.CurrentCamera
		if not cam or not validTarget(cam) then
			firstSeen = nil
			return
		end

		local now = os.clock()
		firstSeen = firstSeen or now
		if (now - firstSeen) * 1000 >= Flags.trigDelay and (now - lastShot) * 1000 >= Flags.trigCooldown then
			lastShot = now
			click()
		end
	end
end

--========================================================
-- MODUŁY v2 (Rapid fire, Chinese hat, Target HUD, Keybind list, Tracers, Anti-void)
--========================================================
do
	local function fireClick()
		local ok = pcall(function() mouse1click() end)
		if ok then return end
		pcall(function()
			local vim = game:GetService("VirtualInputManager")
			local m = UIS:GetMouseLocation()
			vim:SendMouseButtonEvent(m.X, m.Y, 0, true, game, 0)
			vim:SendMouseButtonEvent(m.X, m.Y, 0, false, game, 0)
		end)
	end

	local lastRapid = 0
	local function updateRapid()
		if not Flags.rapidOn or main.Visible then return end
		if not UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then return end
		local now = os.clock()
		if now - lastRapid >= 1 / math.max(Flags.rapidCps, 1) then
			lastRapid = now
			fireClick()
		end
	end

	local hat
	local function updateHat()
		local char = player.Character
		local head = char and char:FindFirstChild("Head")
		if Flags.hatOn and head then
			if not hat or not hat.Parent then
				hat = new("Part", {
					Name = "HVH_Hat", Anchored = true, CanCollide = false, CanQuery = false,
					CanTouch = false, CastShadow = false, Size = Vector3.new(1, 1, 1),
					Material = Enum.Material.Neon, Transparency = 0.35,
				}, workspace)
				new("SpecialMesh", { MeshType = Enum.MeshType.FileMesh, MeshId = "rbxassetid://1033714" }, hat)
			end
			local sz = Flags.hatSize
			local mesh = hat:FindFirstChildOfClass("SpecialMesh")
			if mesh then mesh.Scale = Vector3.new(sz, sz * 0.6, sz) end
			hat.Color = fxColor()
			hat.CFrame = head.CFrame * CFrame.new(0, head.Size.Y / 2 + sz * 0.3, 0) * CFrame.Angles(0, os.clock() * Flags.hatSpin, 0)
		elseif hat then
			hat:Destroy(); hat = nil
		end
	end

	local thud = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0.68, 0),
		Size = UDim2.fromOffset(230, 56), BackgroundColor3 = Theme.bg, BackgroundTransparency = 0.12,
		BorderSizePixel = 0, Visible = false,
	}, gui)
	new("UICorner", { CornerRadius = UDim.new(0, 12) }, thud)
	local ths = new("UIStroke", { Thickness = 1.5, Transparency = 0.25 }, thud); reg(ths, "Color")
	local tname = new("TextLabel", { Position = UDim2.fromOffset(12, 6), Size = UDim2.new(1, -24, 0, 16), BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = Theme.text, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd }, thud)
	local tinfo = new("TextLabel", { Position = UDim2.fromOffset(12, 23), Size = UDim2.new(1, -24, 0, 14), BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = Theme.dim, TextXAlignment = Enum.TextXAlignment.Left }, thud)
	local tbar = new("Frame", { Position = UDim2.new(0, 12, 1, -13), Size = UDim2.new(1, -24, 0, 5), BackgroundColor3 = Theme.off, BorderSizePixel = 0 }, thud)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, tbar)
	local tfill = new("Frame", { Size = UDim2.fromScale(1, 1), BorderSizePixel = 0, BackgroundColor3 = Color3.new(1, 1, 1) }, tbar)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, tfill); Theme.accentGradient(tfill, 0)

	local function updateTargetHud()
		local part = aimCurrent; local model = part and part.Parent; local hum = model and getHumanoid(model)
		if Flags.targetHud and hum then
			local plr = Players:GetPlayerFromCharacter(model); local myRoot = getRoot(player.Character)
			local d = myRoot and (myRoot.Position - part.Position).Magnitude or 0
			thud.Visible = true
			tname.Text = plr and (plr.DisplayName .. "  (@" .. plr.Name .. ")") or model.Name
			tinfo.Text = string.format("%d / %d HP   -   %d st", math.floor(hum.Health + 0.5), math.floor(hum.MaxHealth + 0.5), math.floor(d))
			tfill.Size = UDim2.fromScale(math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1), 1)
		else
			thud.Visible = false
		end
	end

	local kb = new("TextLabel", {
		AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 10, 0.5, 0),
		Size = UDim2.fromOffset(170, 0), AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Theme.bg, BackgroundTransparency = 0.18, BorderSizePixel = 0,
		TextColor3 = Theme.text, Font = Enum.Font.Gotham, TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
		RichText = true, Visible = false,
	}, gui)
	new("UICorner", { CornerRadius = UDim.new(0, 10) }, kb)
	local kbs = new("UIStroke", { Thickness = 1, Transparency = 0.4 }, kb); reg(kbs, "Color")
	new("UIPadding", { PaddingTop = UDim.new(0, 7), PaddingBottom = UDim.new(0, 7), PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, kb)

	local kbDefs = {
		{ "aimOn", "aimKey", "Aimbot" }, { "trigOn", "trigKey", "Triggerbot" },
		{ "flyOn", "flyKey", "Fly" }, { "noclip", "noclipKey", "Noclip" },
		{ "speedOn", "speedKey", "Speed" }, { "espOn", "espKey", "ESP" },
		{ "freecamOn", "freecamKey", "Freecam" }, { "thirdOn", "thirdKey", "Third person" },
		{ "carFly", "carFlyKey", "Car fly" }, { "flingOn", "flingKey", "Walkfling" },
		{ "spinOn", "spinKey", "Anti-aim" }, { "grabOn", "grabKey", "Grab" },
	}
	local function hex(c)
		return string.format("#%02X%02X%02X", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
	end
	local kbTimer = 99
	local function updateKeybinds(dt)
		if not Flags.kbList then kb.Visible = false; return end
		kbTimer = kbTimer + dt; if kbTimer < 0.2 then return end; kbTimer = 0
		local lines = { '<font color="' .. hex(accent) .. '"><b>KEYBINDS</b></font>' }
		for _, def in ipairs(kbDefs) do
			local key = Flags[def[2]]
			if Flags[def[1]] and key and key ~= "None" then
				lines[#lines + 1] = string.format('%s  <font color="#9a90bd">[%s]</font>', def[3], key)
			end
		end
		kb.Visible = #lines > 1; kb.Text = table.concat(lines, "\n")
	end

	local tparams = RaycastParams.new(); tparams.FilterType = Enum.RaycastFilterType.Exclude
	track(UIS.InputBegan:Connect(function(input, processed)
		if processed or not Flags.tracerOn or main.Visible then return end
		if input.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
		local cam = workspace.CurrentCamera; local char = player.Character; local head = char and char:FindFirstChild("Head")
		if not (cam and head) then return end
		local loc = (UIS.MouseBehavior == Enum.MouseBehavior.LockCenter) and (cam.ViewportSize / 2) or UIS:GetMouseLocation()
		local ray = cam:ViewportPointToRay(loc.X, loc.Y)
		tparams.FilterDescendantsInstances = { char }
		local res = workspace:Raycast(ray.Origin, ray.Direction * 1000, tparams)
		local endPos = res and res.Position or (ray.Origin + ray.Direction * 300)
		local life = Flags.tracerLife
		local pA = newEmitterPart(head.Position - Vector3.new(0, 0.3, 0)); local pB = newEmitterPart(endPos)
		local a0 = new("Attachment", {}, pA); local a1 = new("Attachment", {}, pB)
		local w = Flags.tracerWidth
		local beam = new("Beam", { Attachment0 = a0, Attachment1 = a1, Width0 = w, Width1 = w, LightEmission = 1, FaceCamera = true, Segments = 1, Color = ColorSequence.new(fxColor()), Transparency = NumberSequence.new(0) }, pA)
		TweenService:Create(beam, TweenInfo.new(life, Enum.EasingStyle.Quad), { Width0 = 0, Width1 = 0 }):Play()
		Debris:AddItem(pA, life + 0.1); Debris:AddItem(pB, life + 0.1)
	end))

	local safePos, safeT = nil, 0
	local function updateVoid()
		local char = player.Character; local root = getRoot(char)
		if not Flags.voidOn or not root then if not Flags.voidOn then safePos = nil end; return end
		if root.Position.Y < Flags.voidY then
			if safePos then root.AssemblyLinearVelocity = Vector3.zero; root.CFrame = CFrame.new(safePos + Vector3.new(0, 5, 0)) end
		else
			local hum = getHumanoid(char)
			if hum and hum.FloorMaterial ~= Enum.Material.Air and os.clock() - safeT > 0.5 then safeT = os.clock(); safePos = root.Position end
		end
	end

	function X.v2Update(cam, dt)
		updateRapid(); updateHat(); updateTargetHud(); updateKeybinds(dt); updateVoid()
		if X.glowGrad then X.glowGrad.Rotation = (X.glowGrad.Rotation + dt * (Flags.menuGlowSpeed or 40)) % 360 end
	end
end

--========================================================
-- RENDER (co klatkę)
--========================================================
local function renderStep(dt)
	fps = fps + (1 / math.max(dt, 1e-4) - fps) * 0.1
	local cam = workspace.CurrentCamera
	X.flingRender()

	X.npcUpdate(dt)
	X.npcEspUpdate()

	if Flags.espOn then
		updateESP(cam)
	elseif next(espCache) ~= nil then
		clearAllESP()
	end

	if X.freecamActive() then
		fovCircle.Visible = false
	else
		runAimbot(dt)
	end
	X.triggerUpdate()

	if cam then
		local zoom = isBindDown(Flags.zoomKey)
		setProp(cam, "fov", "FieldOfView", zoom or Flags.fovOn, zoom and Flags.zoomFov or Flags.fovVal)
	end

	updateCrosshair()
	updateEffects(cam, dt)
	updateRadar(cam)
	X.update(cam, dt)
	X.v2Update(cam, dt)
	if X.updatePreviewVisuals then
		X.updatePreviewVisuals()
	end

	watermark.Visible = Flags.watermark
	featList.Visible = Flags.featList
	if Flags.featListPos == "Top right" then
		featList.AnchorPoint = Vector2.new(1, 0)
		featList.Position = UDim2.new(1, -10, 0, 40)
		featList.TextXAlignment = Enum.TextXAlignment.Right
	else
		featList.AnchorPoint = Vector2.new(0, 0)
		featList.Position = UDim2.fromOffset(10, 10)
		featList.TextXAlignment = Enum.TextXAlignment.Left
	end

	uiTimer = uiTimer + dt
	if uiTimer > 0.25 then
		uiTimer = 0
		if Flags.watermark then
			local ping = math.floor(player:GetNetworkPing() * 1000)
			watermark.Text = string.format("Projekt HVH | %s | %d fps | %d ms", player.Name, math.floor(fps), ping)
		end
		if Flags.featList then
			local lines = {}
			for _, f in ipairs(featureNames) do
				if Flags[f[1]] then
					lines[#lines + 1] = (f[1] == "aimOn") and (f[2] .. " [" .. tostring(Flags.aimMode) .. "]") or f[2]
				end
			end
			featList.Text = table.concat(lines, "\n")
		end
	end
end

--========================================================
-- UNLOAD
--========================================================
local unloaded = false
local function unload()
	if unloaded then return end
	unloaded = true

	for flag, set in pairs(Setters) do
		if type(Flags[flag]) == "boolean" then set(false) end
	end
	pcall(steppedStep)
	pcall(heartbeatStep, 0)
	pcall(renderStep, 0)
	pcall(stopSpectate)

	for _, c in ipairs(conns) do c:Disconnect() end
	if X.blur then X.blur:Destroy() end
	gui:Destroy()
end

--========================================================
-- CONFIGI
--========================================================
local remote = ReplicatedStorage:FindFirstChild("HVHConfigRemote")
local memoryStore = {}

local function cfgRequest(action, name, json)
	if remote then
		local ok, res = pcall(function() return remote:InvokeServer(action, name, json) end)
		if ok then return res end
	end
	if action == "list" then
		local names = {}; for n in pairs(memoryStore) do table.insert(names, n) end; table.sort(names); return names
	elseif action == "save" then memoryStore[name] = json; return true
	elseif action == "load" then return memoryStore[name]
	elseif action == "delete" then memoryStore[name] = nil; return true end
end

--========================================================
-- BUDOWA MENU
--========================================================
local uiScale = new("UIScale", { Scale = 1 }, main)

-- Karta użytkownika w sidebarze
do
	local card = new("Frame", {
		Size = UDim2.fromOffset(194, 62),
		Position = UDim2.fromOffset(8, 570 - 72),
		BackgroundColor3 = Color3.fromRGB(24, 12, 14),
		BackgroundTransparency = 0.68,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, main)
	new("UICorner", { CornerRadius = UDim.new(0, 12) }, card)
	local cs = new("UIStroke", { Thickness = 1, Transparency = 0.78 }, card); reg(cs, "Color")

	local av = new("ImageLabel", {
		Size = UDim2.fromOffset(44, 44), Position = UDim2.fromOffset(9, 9),
		BackgroundColor3 = Theme.bg, BorderSizePixel = 0, Image = "",
	}, card)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, av)

	new("TextLabel", {
		Position = UDim2.fromOffset(62, 12), Size = UDim2.new(1, -68, 0, 20),
		BackgroundTransparency = 1, Text = player.DisplayName, TextColor3 = Theme.text,
		Font = Enum.Font.GothamBold, TextSize = 15, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
	}, card)
	new("TextLabel", {
		Position = UDim2.fromOffset(62, 34), Size = UDim2.new(1, -68, 0, 16),
		BackgroundTransparency = 1, Text = "v22.1  -  @" .. player.Name, TextColor3 = Theme.dim,
		Font = Enum.Font.Gotham, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
	}, card)

	task.spawn(function()
		local ok, img = pcall(function() return Players:GetUserThumbnailAsync(player.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48) end)
		if ok and img then av.Image = img end
	end)
end

local function setMenuOpen(open)
	if not X.blur then
		X.blur = new("BlurEffect", { Name = "HVH_MenuBlur", Size = 0 }, Lighting)
	end
	local blurSize = (Flags.menuBlurOn == false) and 0 or 16
	if open then
		main.Visible = true
		uiScale.Scale = (Flags.menuScale or 1) * 0.88
		TweenService:Create(uiScale, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = Flags.menuScale or 1 }):Play()
		TweenService:Create(X.blur, TweenInfo.new(0.25), { Size = blurSize }):Play()
	else
		main.Visible = false
		TweenService:Create(X.blur, TweenInfo.new(0.2), { Size = 0 }):Play()
	end
end

local tabAim = addTab("aim  Aimbot")
local tabVis = addTab("eye  Visuals")
local tabFx = addTab("spark  Effects")
local tabWorld = addTab("globe  World")
local tabMisc = addTab("sliders  Misc")
local tabVeh = addTab("car  Vehicles")
local tabSrv = addTab("server  Server")
local tabSkin = addTab("user  Skins")
local tabSet = addTab("gear  Settings")

-- ===== AIMBOT =====
local s = tabAim:Section("left", "General")
s:Toggle("Enabled", "aimOn", false)
s:Dropdown("Aim mode", "aimMode", { "Hold", "Toggle", "Always" }, "Hold")
s:Keybind("Aim key", "aimKey", "MouseButton2")
s:Dropdown("Hitbox", "aimHitbox", { "Head", "Torso", "Root", "Closest" }, "Head")
s:Dropdown("Target priority", "aimPriority", { "Crosshair", "Distance", "Health" }, "Crosshair")
s:Toggle("Team check", "aimTeam", false)
s:Toggle("Visible check", "aimVis", true)
s:Toggle("Target NPCs too", "aimNpc", false)
s:Toggle("Sticky target", "aimSticky", false)

s = tabAim:Section("left", "Triggerbot")
s:Toggle("Enabled", "trigOn", false)
s:Dropdown("Mode", "trigMode", { "Always", "Hold" }, "Always")
s:Keybind("Trigger key (Hold)", "trigKey", "MouseButton3")
s:Dropdown("Hitbox", "trigHitbox", { "Any", "Head", "Torso" }, "Any")
s:Slider("Delay", "trigDelay", 0, 300, 40, 5, " ms")
s:Slider("Cooldown", "trigCooldown", 30, 1000, 120, 10, " ms")
s:Slider("Max distance", "trigDist", 50, 2000, 600, 10, " st")
s:Toggle("Team check", "trigTeam", false)
s:Toggle("Target NPCs", "trigNpc", false)
s:Toggle("Only with tool equipped", "trigTool", false)

s = tabAim:Section("right", "Tuning")
s:Slider("FOV", "aimFov", 10, 500, 120, 1, " px")
s:Slider("Smoothness", "aimSmooth", 1, 30, 6, 1)
s:Slider("Prediction", "aimPredict", 0, 0.3, 0, 0.01, " s")
s:Slider("Aim shake", "aimShake", 0, 3, 0, 0.1, " deg")
s:Slider("Max distance", "aimDist", 50, 2000, 1000, 10, " st")
s:Toggle("Draw FOV circle", "aimDrawFov", true)
s:Dropdown("Reticle style", "aimFovStyle", { "Circle", "Square", "Cross", "Dot", "Corners" }, "Circle")
s:Toggle("Fill reticle", "aimFovFill", false)
s:Toggle("Keep centered on screen", "aimFovCenter", false)
s:Toggle("Target line", "aimShowLine", false)
s:Toggle("Highlight target", "aimTargetHl", false)

s = tabAim:Section("right", "Hitbox expander")
s:Toggle("Enabled", "hbOn", false)
s:Slider("Size", "hbSize", 2, 100, 8, 1)
s:Slider("Transparency", "hbTransparency", 0, 1, 0.6, 0.05)
s:Dropdown("Part", "hbPart", { "Head", "HumanoidRootPart", "Both" }, "HumanoidRootPart")
s:Toggle("Team check", "hbTeam", false)

-- ===== VISUALS =====
s = tabVis:Section("left", "ESP")
s:Toggle("Enabled", "espOn", false)
s:Keybind("ESP key", "espKey", "None")
s:Toggle("Box", "espBox", true)
s:Dropdown("Box style", "espBoxStyle", { "Full", "Corner" }, "Full")
s:Toggle("Box fill", "espFill", false)
s:Toggle("Name", "espName", true)
s:Dropdown("Name type", "espNameType", { "Username", "Display name", "Both" }, "Username")
s:Toggle("Health text", "espHpText", false)
s:Toggle("Health bar", "espHealth", true)
s:Toggle("Distance", "espDist", true)
s:Toggle("Weapon (tool)", "espTool", false)
s:Toggle("Skeleton", "espSkeleton", false)
s:Toggle("Snaplines", "espSnap", false)
s:Toggle("Head dot", "espHeadDot", false)
s:Toggle("Look direction", "espLookDir", false)
s:Toggle("Off-screen arrows", "espArrows", false)
s:Toggle("Team check", "espTeam", false)
s:Toggle("Include NPCs", "espNpc", false)
s:Slider("NPC scan rate", "npcScanRate", 0.2, 5, 1, 0.1, " s")
s:Toggle("Footstep ESP", "espFootsteps", false)

s = tabVis:Section("right", "Style")
s:Toggle("Chams", "espChams", false)
s:Dropdown("Chams style", "chamsStyle", { "Fill + outline", "Outline only", "Fill only" }, "Fill + outline")
s:Toggle("Chams pulse", "chamsPulse", false)
s:Slider("Chams transparency", "chamsTrans", 0, 1, 0.5, 0.05)
s:Slider("Box fill transparency", "fillTrans", 0, 1, 0.7, 0.05)
s:Dropdown("ESP color", "espColor", { "Accent", "Team", "Rainbow", "Custom", "White", "Red", "Green", "Purple", "Yellow", "Cyan" }, "Accent")
s:Slider("Custom hue", "espHue", 0, 360, 280, 1)
s:Toggle("Visible / hidden colors", "espVisColors", false)
s:Slider("Visible hue", "espHueVis", 0, 360, 130, 1)
s:Slider("Hidden hue", "espHueHid", 0, 360, 0, 1)
s:Slider("Max distance", "espMaxDist", 100, 5000, 1500, 50, " st")
s:Slider("Line thickness", "espLineThick", 1, 4, 1, 1)
s:Dropdown("Snapline origin", "snapOrigin", { "Bottom", "Center", "Top" }, "Bottom")
s:Slider("Arrow radius", "arrowRadius", 60, 500, 200, 5, " px")
s:Slider("Arrow size", "arrowSize", 8, 30, 14, 1, " px")

s = tabVis:Section("right", "Radar")
s:Toggle("Enabled", "radarOn", false)
s:Slider("Size", "radarSize", 80, 260, 150, 5, " px")
s:Slider("Range", "radarRange", 50, 600, 200, 10, " st")
s:Dropdown("Position", "radarPos", { "Bottom left", "Bottom right", "Top right", "Left middle" }, "Bottom left")
s:Toggle("Team check", "radarTeam", false)

s = tabVis:Section("right", "HUD")
s:Toggle("Hit log", "hitLog", false)
s:Toggle("Hurt flash", "hurtFlash", false)
s:Toggle("Velocity indicator", "velOn", false)
s:Toggle("Info panel", "infoOn", false)

s = tabVis:Section("right", "HUD+")
s:Toggle("Target HUD (aimbot target)", "targetHud", false)
s:Toggle("Keybind list", "kbList", false)

-- ===== EFFECTS =====
s = tabFx:Section("left", "Local player")
s:Toggle("Self chams", "selfChams", false)
s:Slider("Self chams transparency", "selfChamsTrans", 0, 1, 0.5, 0.05)
s:Toggle("Aura particles", "auraOn", false)
s:Dropdown("Aura style", "auraStyle", { "Sparkles", "Fire", "Smoke" }, "Sparkles")
s:Slider("Aura density", "auraRate", 5, 100, 30, 1)
s:Toggle("Trail", "trailOn", false)
s:Slider("Trail length", "trailLife", 0.2, 3, 0.8, 0.1, " s")
s:Slider("Trail width", "trailWidth", 0.2, 3, 0.8, 0.1)
s:Toggle("Jump circles", "jumpCircles", false)
s:Toggle("Landing shockwave", "landFx", false)
s:Toggle("Step dust", "stepFx", false)
s:Toggle("Orbiting orbs", "orbsOn", false)
s:Slider("Orb count", "orbCount", 1, 8, 4, 1)
s:Slider("Orb radius", "orbRadius", 2, 8, 4, 0.5)
s:Slider("Orb speed", "orbSpeed", 0.5, 6, 2, 0.1)

s = tabFx:Section("left", "Effect color")
s:Dropdown("Color", "fxColor", { "Accent", "Rainbow", "Custom", "White" }, "Accent")
s:Slider("Custom hue", "fxHue", 0, 360, 200, 1)

s = tabFx:Section("right", "Ambient particles")
s:Toggle("Enabled", "ambOn", false)
s:Dropdown("Type", "ambType", { "Snow", "Petals", "Ash", "Fireflies", "Embers" }, "Snow")
s:Slider("Density", "ambRate", 20, 400, 120, 5)

s = tabFx:Section("right", "Hit effects")
s:Toggle("Hitmarker", "hitMarker", false)
s:Toggle("Hit sound", "hitSound", false)
s:Dropdown("Sound", "hitSoundType", { "Ping", "Bass", "Snap", "Click", "Switch", "Button" }, "Ping")
s:Slider("Sound pitch", "hitPitch", 0.5, 2, 1.2, 0.05)
s:Toggle("Hit particles", "hitParticles", false)
s:Toggle("Damage numbers", "hitDmg", false)
s:Toggle("Kill beam", "killBeam", false)
s:Toggle("Team check", "hitTeam", false)

-- ===== WORLD =====
s = tabWorld:Section("left", "Camera")
s:Toggle("FOV changer", "fovOn", false)
s:Slider("FOV", "fovVal", 30, 120, 90, 1)
s:Keybind("Zoom key (hold)", "zoomKey", "None")
s:Slider("Zoom FOV", "zoomFov", 5, 60, 25, 1)
s:Toggle("Third person", "thirdOn", false)
s:Keybind("Third person key", "thirdKey", "None")
s:Slider("Camera distance", "thirdDist", 3, 40, 12, 1, " st")
s:Toggle("Freecam", "freecamOn", false)
s:Keybind("Freecam key", "freecamKey", "None")
s:Slider("Freecam speed", "freecamSpeed", 5, 200, 40, 1)

s = tabWorld:Section("left", "Crosshair")
s:Toggle("Custom crosshair", "crosshair", false)
s:Slider("Size", "chSize", 2, 30, 8, 1)
s:Slider("Gap", "chGap", 0, 20, 4, 1)
s:Slider("Thickness", "chThick", 1, 4, 2, 1)

s = tabWorld:Section("right", "Lighting")
s:Toggle("Fullbright", "fullbright", false)
s:Toggle("Time changer", "timeOn", false)
s:Slider("Time of day", "timeVal", 0, 24, 14, 0.5, " h")

s = tabWorld:Section("right", "Color grading")
s:Toggle("Color correction", "ccOn", false)
s:Slider("Saturation", "ccSat", -1, 1, 0, 0.05)
s:Slider("Contrast", "ccContrast", -0.5, 0.5, 0, 0.05)
s:Slider("Tint hue", "ccHue", 0, 360, 0, 1)
s:Slider("Tint amount", "ccTint", 0, 1, 0, 0.05)
s:Toggle("Bloom", "bloomOn", false)
s:Slider("Bloom intensity", "bloomInt", 0, 3, 1, 0.1)
s:Toggle("Atmosphere tint", "atmOn", false)
s:Slider("Atmosphere density", "atmDensity", 0, 0.6, 0.3, 0.02)
s:Slider("Atmosphere haze", "atmHaze", 0, 10, 2, 0.5)
s:Slider("Atmosphere hue", "atmHue", 0, 360, 210, 1)
s:Toggle("Sun rays", "sunOn", false)
s:Slider("Sun rays intensity", "sunInt", 0, 1, 0.25, 0.05)
s:Toggle("Exposure", "exposureOn", false)
s:Slider("Exposure value", "exposureVal", -3, 3, 0, 0.1)
s:Toggle("Depth of field", "dofOn", false)
s:Slider("DoF focus distance", "dofFocus", 5, 300, 60, 5, " st")
s:Slider("DoF focus radius", "dofRadius", 5, 200, 40, 5, " st")
s:Slider("DoF blur", "dofFar", 0, 1, 0.3, 0.05)

do
	s = tabWorld:Section("right", "Sky")
	s:Toggle("Custom sky", "skyOn", false)
	s:Slider("Stars", "skyStars", 0, 5000, 3000, 100)
	s:Toggle("Hide sun & moon", "skyHideBodies", false)
	s:Slider("Sky rotation", "skyRot", 0, 360, 0, 5, " deg")
	local skyBox = s:TextArea("skybox IMAGE ids: 1 id for all faces, or 6 ids (bk, dn, ft, lf, rt, up)", 48)
	X.bindSkyUi(skyBox)

	local presets = {
		["Cyberpunk 2077"] = {
			timeOn = true, timeVal = 0.5, skyOn = true, skyStars = 2200, skyHideBodies = true, skyRot = 15,
			atmOn = true, atmDensity = 0.52, atmHaze = 7.5, atmHue = 265, ccOn = true, ccSat = 0.35, ccContrast = 0.18, ccHue = 300, ccTint = 0.22,
			bloomOn = true, bloomInt = 1.85, sunOn = true, sunInt = 0.45, exposureOn = true, exposureVal = -0.35,
			dofOn = true, dofFocus = 45, dofRadius = 28, dofFar = 0.55, fullbright = false,
			selfChams = true, selfChamsTrans = 0.55, auraOn = true, auraStyle = "Sparkles", auraRate = 45,
			trailOn = true, trailLife = 1.1, trailWidth = 1.0, orbsOn = true, orbCount = 5, orbRadius = 4.5, orbSpeed = 2.4,
			fxColor = "Custom", fxHue = 195, espColor = "Cyan", accentHue = 195,
		},
		["Cyberpunk Magenta"] = {
			timeOn = true, timeVal = 22.5, skyOn = true, skyStars = 2800, skyHideBodies = true,
			atmOn = true, atmDensity = 0.48, atmHaze = 6.5, atmHue = 310, ccOn = true, ccSat = 0.4, ccContrast = 0.22, ccHue = 320, ccTint = 0.28,
			bloomOn = true, bloomInt = 2.1, sunOn = true, sunInt = 0.35, exposureOn = true, exposureVal = -0.45,
			dofOn = true, dofFocus = 40, dofRadius = 22, dofFar = 0.6, fxColor = "Custom", fxHue = 320, espColor = "Purple", accentHue = 310,
		},
		["Night City Rain"] = {
			timeOn = true, timeVal = 1, skyOn = true, skyStars = 1800, skyHideBodies = true,
			atmOn = true, atmDensity = 0.58, atmHaze = 9, atmHue = 210, ccOn = true, ccSat = 0.15, ccContrast = 0.12, ccHue = 200, ccTint = 0.18,
			bloomOn = true, bloomInt = 1.4, sunOn = false, exposureOn = true, exposureVal = -0.55,
			dofOn = true, dofFocus = 35, dofRadius = 25, dofFar = 0.65, ambOn = true, ambType = "Ash", ambRate = 180, fxColor = "Cyan", accentHue = 195,
		},
		Night = { timeOn = true, timeVal = 0, atmOn = true, atmDensity = 0.35, atmHaze = 3, atmHue = 235, skyOn = true, skyStars = 5000, ccOn = true, ccSat = -0.1, ccContrast = 0.1, ccHue = 230, ccTint = 0.15 },
		Sunset = { timeOn = true, timeVal = 18, atmOn = true, atmDensity = 0.4, atmHaze = 4, atmHue = 20, ccOn = true, ccSat = 0.25, ccContrast = 0.05, ccHue = 20, ccTint = 0.2 },
		["Purple haze"] = { timeOn = true, timeVal = 21, atmOn = true, atmDensity = 0.45, atmHaze = 5, atmHue = 285, skyOn = true, skyStars = 3500, ccOn = true, ccSat = 0.2, ccContrast = 0.05, ccHue = 285, ccTint = 0.25 },
		Overcast = { timeOn = true, timeVal = 13, atmOn = true, atmDensity = 0.5, atmHaze = 8, atmHue = 210, ccOn = true, ccSat = -0.5, ccContrast = -0.1, ccHue = 210, ccTint = 0.1 },
	}
	s:Dropdown("Preset", "skyPreset", { "Cyberpunk 2077", "Cyberpunk Magenta", "Night City Rain", "Night", "Sunset", "Purple haze", "Overcast" }, "Cyberpunk 2077")
	s:Button("Apply preset", function()
		local set = presets[Flags.skyPreset]
		if set then
			for k, v in pairs(set) do if Setters[k] then Setters[k](v) end end
			if set.accentHue and Setters.accentHue then Setters.accentHue(set.accentHue) end
			notify("Preset applied: " .. Flags.skyPreset)
		end
	end)
	s:Button("Turn off world effects", function()
		for _, k in ipairs({ "skyOn", "timeOn", "atmOn", "ccOn", "bloomOn", "sunOn", "fullbright", "exposureOn", "dofOn" }) do if Setters[k] then Setters[k](false) end end
		notify("World effects off")
	end)
end

-- ===== MISC =====
s = tabMisc:Section("left", "Movement")
s:Toggle("Speed", "speedOn", false)
s:Keybind("Speed key", "speedKey", "None")
s:Slider("Speed value", "speedVal", 16, 200, 50, 1)
s:Toggle("Jump power", "jumpOn", false)
s:Slider("Jump value", "jumpVal", 50, 300, 100, 1)
s:Toggle("Bunny hop", "bhop", false)
s:Toggle("Auto strafe", "autoStrafe", false)
s:Slider("Strafe accel", "strafeAccel", 0, 60, 12, 1)
s:Slider("Strafe max speed", "strafeMax", 20, 150, 60, 1)
s:Toggle("Edge jump", "edgeJump", false)
s:Toggle("Infinite jump", "infJump", false)
s:Toggle("Noclip", "noclip", false)
s:Keybind("Noclip key", "noclipKey", "None")
s:Toggle("Fly", "flyOn", false)
s:Keybind("Fly key", "flyKey", "None")
s:Slider("Fly speed", "flySpeed", 10, 200, 60, 1)
s:Toggle("Gravity", "gravOn", false)
s:Slider("Gravity value", "gravVal", 0, 400, 100, 1)
s:Toggle("Click teleport", "ctpOn", false)
s:Keybind("Click TP key", "ctpKey", "T")

s = tabMisc:Section("left", "Combat extras")
s:Toggle("Rapid fire (hold LMB)", "rapidOn", false)
s:Slider("Clicks per second", "rapidCps", 2, 40, 12, 1)
s:Toggle("Bullet tracers", "tracerOn", false)
s:Slider("Tracer lifetime", "tracerLife", 0.1, 2, 0.5, 0.05, " s")
s:Slider("Tracer width", "tracerWidth", 0.05, 1, 0.2, 0.05)

s = tabMisc:Section("left", "Cosmetic / safety")
s:Toggle("Chinese hat", "hatOn", false)
s:Slider("Hat size", "hatSize", 1, 6, 2.5, 0.1)
s:Slider("Hat spin", "hatSpin", 0, 10, 2, 0.1)
s:Toggle("Anti-void (back to last safe spot)", "voidOn", false)
s:Slider("Void height (Y)", "voidY", -500, 100, -100, 5)

s = tabMisc:Section("right", "Anti-aim (visual)")
s:Toggle("Enabled", "spinOn", false)
s:Keybind("Anti-aim key", "spinKey", "None")
s:Dropdown("Mode", "spinMode", { "Spin", "Jitter", "Backwards", "Sideways", "Static", "Random", "Sway", "Manual" }, "Spin")
s:Dropdown("Base direction", "aaBase", { "Camera", "Nearest enemy", "World" }, "Camera")
s:Slider("Yaw offset", "aaOffset", -180, 180, 0, 1, " deg")
s:Slider("Spin speed", "spinSpeed", 1, 60, 20, 1)
s:Dropdown("Spin direction", "aaSpinDir", { "Right", "Left" }, "Right")
s:Slider("Jitter / sway range", "jitterRange", 10, 180, 60, 1, " deg")
s:Slider("Jitter rate", "aaJitterRate", 1, 60, 30, 1, " /s")
s:Slider("Sway speed", "aaSwaySpeed", 0.5, 10, 3, 0.1)
s:Slider("Random interval", "aaRandomInterval", 0.05, 2, 0.3, 0.05, " s")
s:Dropdown("Sideways direction", "aaSideDir", { "Left", "Right" }, "Left")
s:Keybind("Manual: left", "aaLeftKey", "None")
s:Keybind("Manual: right", "aaRightKey", "None")
s:Keybind("Manual: back", "aaBackKey", "None")
s:Dropdown("Pitch (look up/down)", "aaPitchMode", { "Off", "Down", "Up", "Random", "Oscillate" }, "Off")
s:Slider("Pitch angle", "aaPitchAngle", 5, 89, 60, 1, " deg")
s:Slider("Pitch oscillate speed", "aaPitchSpeed", 0.5, 10, 3, 0.1)

s = tabMisc:Section("right", "Anti-aim animation")
X.bindLeanAnimUi(s:TextBox("Lean animation ID - rbxassetid lub samo ID", DEFAULT_LEAN_ANIM_ID))
s:Label("Jesli pole ma ID animacji z Roblox, pitch odtworzy ja w petli zamiast reczne zginac Waist/Neck.")

s = tabMisc:Section("right", "Anti-aim conditions")
s:Toggle("Only when standing still", "aaOnlyStanding", false)
s:Toggle("Pause in the air", "aaDisableAir", false)
s:Toggle("Only when an enemy is near", "aaOnlyEnemyNear", false)
s:Slider("Enemy distance", "aaEnemyDist", 10, 500, 80, 5, " st")
s:Toggle("Enemy team check", "aaTeam", false)
s:Toggle("Show indicator", "aaIndicator", false)

s = tabMisc:Section("right", "Players")
local selLabel = s:Label("Selected: -")
local playerList = s:PlayerList(110, function(plr)
	selLabel.Text = "Selected: " .. (plr and (plr.Name .. (ignored[plr] and " (ignored)" or "")) or "-")
end)
s:Button("Teleport to player", function() local plr = playerList.get(); if plr and teleportToPlayer(plr) then notify("Teleported to " .. plr.Name) else notify("Select a player first") end end)
s:Button("Spectate player", function() local plr = playerList.get(); if plr and spectatePlayer(plr) then notify("Spectating " .. plr.Name) else notify("Select a player first") end end)
s:Button("Stop spectating", function() stopSpectate(); notify("Camera restored") end)
s:Button("Add / remove from ignore list", function()
	local plr = playerList.get()
	if plr then ignored[plr] = (not ignored[plr]) or nil; selLabel.Text = "Selected: " .. plr.Name .. (ignored[plr] and " (ignored)" or ""); notify(ignored[plr] and (plr.Name .. " ignored") or (plr.Name .. " removed from ignore list"))
	else notify("Select a player first") end
end)
s:Button("Clear ignore list", function() for k in pairs(ignored) do ignored[k] = nil end; notify("Ignore list cleared") end)

s = tabMisc:Section("right", "Utility")
s:Toggle("Anti-AFK", "antiAfk", false)

-- ===== VEHICLES =====
s = tabVeh:Section("left", "Car cheats")
s:Toggle("Car fly", "carFly", false); s:Keybind("Car fly key", "carFlyKey", "None"); s:Slider("Fly speed", "carFlySpeed", 20, 400, 120, 5); s:Toggle("Face camera while flying", "carFaceCam", true)
s:Toggle("Nitro", "carNitro", false); s:Keybind("Nitro key (hold)", "carNitroKey", "LeftShift"); s:Slider("Nitro acceleration", "nitroAccel", 20, 300, 80, 5); s:Slider("Nitro max speed", "nitroMax", 50, 500, 200, 5)
s:Toggle("Boost flames", "carFlames", true); s:Keybind("Handbrake (hold)", "carBrakeKey", "X"); s:Keybind("Car jump key", "carJumpKey", "None"); s:Slider("Car jump force", "carJump", 20, 150, 60, 5)
s:Toggle("Anti-flip (auto upright)", "carAntiFlip", false); s:Button("Flip car upright", function() if X.flipCar() then notify("Car flipped") else notify("Sit in a vehicle first") end end)

s = tabVeh:Section("left", "VehicleSeat overrides")
s:Toggle("Override seat stats", "vsOn", false); s:Slider("Max speed", "vsMax", 25, 400, 120, 5); s:Slider("Torque", "vsTorque", 10, 1000, 200, 10); s:Slider("Turn speed", "vsTurn", 1, 10, 3, 0.5)

s = tabVeh:Section("right", "Vehicle ESP")
s:Toggle("Enabled", "vehEsp", false); s:Slider("Max distance", "vehEspDist", 100, 3000, 800, 50, " st")
s:Button("Teleport to nearest free vehicle", function() local ok, info = X.enterNearest(); if ok then notify("Teleported to a vehicle (" .. tostring(info) .. " st)") else notify(tostring(info)) end end)

s = tabVeh:Section("right", "Grab tool")
s:Toggle("Enabled", "grabOn", false); s:Keybind("Grab key (hold)", "grabKey", "V"); s:Keybind("Throw key", "throwKey", "R"); s:Slider("Range", "grabRange", 20, 500, 150, 10, " st"); s:Slider("Strength", "grabPower", 5, 40, 18, 1); s:Slider("Throw force", "throwForce", 50, 2000, 300, 10); s:Toggle("Show grab beam", "grabBeam", true)

s = tabVeh:Section("right", "Walkfling")
s:Toggle("Enabled", "flingOn", false); s:Keybind("Fling key", "flingKey", "None"); s:Slider("Power", "flingPower", 1000, 100000, 10000, 1000); s:Toggle("Pause near ignored players", "flingGuard", true)

-- ===== SERVER =====
do
	s = tabSrv:Section("left", "Staff / admins")
	local staffLabel = s:Label("Staff online: -")
	s:Toggle("Show staff banner on screen", "staffList", false); s:Toggle("Alert when staff joins", "staffAlert", false); s:Slider("Min group rank", "staffMinRank", 1, 255, 100, 1)
	local staffBox = s:TextBox("extra staff UserIds (comma-separated)", ""); X.bindStaffUi(staffBox, staffLabel)
	s:Button("Refresh now", function() X.staffRefresh(); notify("Staff list refreshed") end)
	s:Button("Print staff to Output", function() notify("Staff online: " .. X.staffPrint()) end)
end

s = tabSrv:Section("left", "Logs")
s:Toggle("Death log (killfeed)", "deathLog", false); s:Toggle("Show kill distance", "deathDist", true); s:Toggle("Print deaths to Output", "deathPrint", false); s:Toggle("Join / leave log", "joinLog", false); s:Slider("Log lines", "feedLines", 3, 10, 6, 1)
s:Button("Clear log", function() X.clearFeed() end)

s = tabSrv:Section("right", "Server info")
X.bindServerInfo(s:Label("-"))

-- ===== SKINS =====
do
	s = tabSkin:Section("left", "Avatar skin")
	local idBox = s:TextBox("UserId or username", ""); local skinLabel = s:Label("Current: your own avatar"); X.bindSkinUi(skinLabel)
	s:Button("Apply skin", function() local ok, err = X.applySkin(idBox.Text); notify(ok and "Skin applied" or ("Failed: " .. tostring(err))) end)
	s:Button("Reset to your avatar", function() X.resetSkin(); notify("Reset to your own avatar") end)
	s:Toggle("Keep skin after respawn", "skinPersist", false)
end

-- ===== SETTINGS =====
-- ===== CONFIG (uklad jak na makiecie) =====
do
	local sL = tabSet:Section("left", "")
	local sR = tabSet:Section("right", "")
	local C = { selected = "default", names = {}, rows = {} }

	function C.decode(text)
		if type(text) ~= "string" or text == "" then return nil end
		local ok, data = pcall(function() return HttpService:JSONDecode(text) end)
		if ok and type(data) == "table" then return data end
		return nil
	end
	function C.apply(name)
		local raw = cfgRequest("load", name); local data = C.decode(raw)
		return applyConfigData(data, true)
	end

	function C.paint()
		for _, r in ipairs(C.rows) do r:Destroy() end
		C.rows = {}
		local names = {}
		for _, n in ipairs(C.names) do names[#names + 1] = n end
		if not table.find(names, C.selected) then table.insert(names, 1, C.selected) end
		for i, n in ipairs(names) do
			local on = (n == C.selected)
			local b = new("TextButton", {
				Size = UDim2.new(1, 0, 0, 44), BorderSizePixel = 0, Text = "", AutoButtonColor = false, LayoutOrder = i,
				BackgroundColor3 = on and Color3.fromRGB(32, 32, 34) or Theme.off,
			}, C.list)
			new("UICorner", { CornerRadius = UDim.new(0, 8) }, b)
			local gi = X.icon("gear", b, 20)
			gi.root.Position = UDim2.fromOffset(14, 12)
			gi.set(on and Color3.new(1, 1, 1) or Theme.dim)
			new("TextLabel", {
				Size = UDim2.new(1, -56, 1, 0), Position = UDim2.fromOffset(48, 0), BackgroundTransparency = 1,
				Text = n, TextColor3 = on and Color3.new(1, 1, 1) or Theme.dim, Font = Enum.Font.GothamBold, TextSize = 15,
				TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
			}, b)
			b.MouseButton1Click:Connect(function() playUi(); C.select(n) end)
			C.rows[#C.rows + 1] = b
		end
	end
	function C.select(name)
		C.selected = name
		C.sel.Text = "Selected config: " .. name
		C.paint()
	end
	function C.refresh()
		local names = cfgRequest("list"); C.names = {}
		if type(names) == "table" then for _, n in ipairs(names) do if n:sub(1, 2) ~= "__" then C.names[#C.names + 1] = n end end end
		C.paint()
	end
	function C.save(name)
		local ok = cfgRequest("save", name, HttpService:JSONEncode(Flags))
		notify(ok and ("Saved: " .. name) or "Save failed (invalid name?)")
		return ok
	end

	-- lewa kolumna: odswiez, lista configow, Create, Import
	C.rr = new("Frame", { Size = UDim2.new(1, 0, 0, 26), BackgroundTransparency = 1, LayoutOrder = nextOrder(sL) }, sL.frame)
	register(sL, "", C.rr, false)
	C.rb = new("TextButton", {
		Size = UDim2.fromOffset(26, 26), BackgroundTransparency = 1, Text = "",
	}, C.rr)
	do
		local ri = X.icon("refresh", C.rb, 18)
		ri.root.Position = UDim2.fromOffset(4, 4)
		ri.set(Color3.fromRGB(215, 215, 220))
	end
	C.rb.MouseButton1Click:Connect(function() playUi(); C.refresh() end)

	C.list = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = nextOrder(sL) }, sL.frame)
	new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, C.list)
	register(sL, "", C.list, false)

	function C.field(sec, placeholder, btnText, onClick)
		local row = new("Frame", { Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1, LayoutOrder = nextOrder(sec) }, sec.frame)
		local box = new("TextBox", {
			Size = UDim2.new(1, -96, 1, 0), BackgroundColor3 = Theme.off, BorderSizePixel = 0,
			Text = "", PlaceholderText = placeholder, PlaceholderColor3 = Color3.fromRGB(90, 90, 96),
			TextColor3 = Theme.text, Font = Enum.Font.GothamMedium, TextSize = 14,
			ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left,
		}, row)
		new("UICorner", { CornerRadius = UDim.new(0, 8) }, box)
		new("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 10) }, box)
		local b = new("TextButton", {
			AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.new(0, 86, 1, 0),
			BackgroundColor3 = Color3.fromRGB(28, 28, 30), BorderSizePixel = 0, Text = btnText,
			TextColor3 = Theme.text, Font = Enum.Font.GothamMedium, TextSize = 15, AutoButtonColor = false,
		}, row)
		new("UICorner", { CornerRadius = UDim.new(0, 8) }, b)
		hover(b, Color3.fromRGB(28, 28, 30), Theme.hover)
		b.MouseButton1Click:Connect(function() playUi(); onClick(box) end)
		register(sec, "", row, false)
	end
	C.field(sL, "Enter config name...", "Create", function(box)
		local name = box.Text
		if C.save(name) then C.select(name); box.Text = "" end
		C.refresh()
	end)
	C.field(sL, "Enter config name for import", "Import", function(box)
		local name = box.Text
		if C.apply(name) then notify("Loaded: " .. name); C.select(name); box.Text = "" else notify("Config not found") end
	end)

	-- prawa kolumna: wybrany config + Load / Save / Share / Delete
	C.sel = new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
		Text = "Selected config: default", TextColor3 = Theme.text, Font = Enum.Font.GothamBold, TextSize = 16,
		TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = nextOrder(sR),
	}, sR.frame)
	register(sR, "", C.sel, false)

	C.grid = new("Frame", { Size = UDim2.new(1, 0, 0, 92), BackgroundTransparency = 1, LayoutOrder = nextOrder(sR) }, sR.frame)
	register(sR, "", C.grid, false)
	function C.bigBtn(text, kind, pos, primary, cb)
		local base = Color3.fromRGB(26, 26, 28)
		local b = new("TextButton", {
			Size = UDim2.new(0.5, -6, 0, 42), Position = pos, BorderSizePixel = 0,
			BackgroundColor3 = primary and Color3.new(1, 1, 1) or base,
			Text = "", AutoButtonColor = false,
		}, C.grid)
		new("UICorner", { CornerRadius = UDim.new(0, 8) }, b)
		local holder = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(0, 20), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1,
		}, b)
		new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center,
			Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder,
		}, holder)
		new("TextLabel", {
			Size = UDim2.fromOffset(0, 20), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1,
			Text = text, TextColor3 = Color3.new(1, 1, 1), Font = Enum.Font.GothamBold, TextSize = 15, LayoutOrder = 1,
		}, holder)
		local ic = X.icon(kind, holder, 18)
		ic.root.LayoutOrder = 2
		ic.set(Color3.new(1, 1, 1))
		if primary then
			local g = new("UIGradient", { Rotation = 90 }, b)
			onAccent(function()
				g.Color = ColorSequence.new(accent, Color3.new(accent.R * 0.62, accent.G * 0.62, accent.B * 0.62))
			end)
		else
			hover(b, base, Theme.hover)
		end
		b.MouseButton1Click:Connect(function() playUi(); cb() end)
	end
	C.bigBtn("Load", "down", UDim2.new(0, 0, 0, 0), true, function()
		if C.apply(C.selected) then notify("Loaded: " .. C.selected) else notify("Config not found") end
	end)
	C.bigBtn("Save", "up", UDim2.new(0.5, 6, 0, 0), false, function() C.save(C.selected); C.refresh() end)
	C.bigBtn("Share", "share", UDim2.new(0, 0, 0, 50), false, function()
		local ok, code = pcall(function() return HttpService:JSONEncode(Flags) end)
		if ok then C.text.Text = code; print("[Projekt HVH] generated config:\n" .. code); notify("Config code generated - copy it from the box") else notify("Config generation failed", 3) end
	end)
	C.bigBtn("Delete", "trash", UDim2.new(0.5, 6, 0, 50), false, function()
		cfgRequest("delete", C.selected); notify("Deleted: " .. C.selected); C.refresh()
	end)

	sR:Button("Set as autoload", function() local ok = cfgRequest("save", "__autoload", HttpService:JSONEncode({ name = C.selected })); notify(ok and ("Autoload: " .. C.selected) or "Autoload failed") end)
	sR:Button("Clear autoload", function() cfgRequest("delete", "__autoload"); notify("Autoload cleared") end)
	C.text = sR:TextArea("copy / paste JSON config here", 110)
	sR:Button("Load config code", function() local data = C.decode(C.text.Text); if type(data) == "table" then for flag, value in pairs(data) do if Setters[flag] then Setters[flag](value) end end; if applyMenuBg then applyMenuBg() end; notify("Config loaded") else notify("Invalid config JSON") end end)
	sR:Button("Reset all to defaults", function() for flag, set in pairs(Setters) do if flag ~= "menuKey" and Defaults[flag] ~= nil then set(Defaults[flag]) end end; notify("All settings reset") end)

	C.paint()
	task.spawn(C.refresh)
	task.spawn(function()
		local json = cfgRequest("load", "__autoload")
		if type(json) == "string" then local ok, data = pcall(function() return HttpService:JSONDecode(json) end); if ok and type(data) == "table" and type(data.name) == "string" then if C.apply(data.name) then C.select(data.name); notify("Autoloaded: " .. data.name, 3) end end end
	end)
	X.decodeConfigText = C.decode
end

s = tabSet:Section("left", "Menu")
s:Keybind("Menu key", "menuKey", "G")
s:Slider("Accent hue", "accentHue", 0, 360, 355, 1, "", function(h)
	setAccent(Color3.fromHSV(h / 360, 0.85, 0.86))
end)
do
	local themes = {
		Violet = { 270, 0.12 }, Cyber = { 190, 0.38 }, Sunset = { 12, 0.12 },
		Ocean = { 205, 0.10 }, Mint = { 150, 0.15 }, Blood = { 355, 0.04 },
	}
	s:Dropdown("Color theme", "themePreset", { "Violet", "Cyber", "Sunset", "Ocean", "Mint", "Blood" }, "Blood",
		function(name)
			local p = themes[name]
			if p then
				Theme.shift = p[2]
				if Setters.accentHue then Setters.accentHue(p[1]) end
			end
		end)
end
s:Toggle("Blur behind menu", "menuBlurOn", true)
s:Slider("Border glow speed", "menuGlowSpeed", 0, 180, 40, 5)
s:Keybind("Panic key (unload)", "panicKey", "None")
s:Toggle("Watermark", "watermark", false)
s:Toggle("Active features list", "featList", false)
s:Slider("Menu scale", "menuScale", 0.7, 1.3, 1, 0.05, "", function(v) uiScale.Scale = v end)
s:Toggle("Rainbow accent", "rainbowAccent", false, function(on) if not on and Flags.accentHue then setAccent(Color3.fromHSV(Flags.accentHue / 360, 0.85, 0.86)) end end)
s:Swatches("Accent presets", { 195, 310, 265, 215, 130, 0, 320, 25 }, function(h) if Setters.accentHue then Setters.accentHue(h) end end)
s:Dropdown("Active list position", "featListPos", { "Top left", "Top right" }, "Top left")
s:Toggle("UI click sounds", "uiSounds", false)

s:Toggle("Menu background", "menuBgOn", false, function() applyMenuBg() end)
s:Slider("Bg transparency", "menuBgTrans", 0, 1, 0.35, 0.05, "", function() applyMenuBg() end)
local menuBgBox = s:TextBox("decal / image asset id", "")
Flags.menuBgId = ""; Defaults.menuBgId = ""
Setters.menuBgId = function(v) Flags.menuBgId = tostring(v or ""); if menuBgBox then menuBgBox.Text = Flags.menuBgId end; applyMenuBg() end
menuBgBox.FocusLost:Connect(function() Setters.menuBgId(menuBgBox.Text) end)
menuBgBox:GetPropertyChangedSignal("Text"):Connect(function() Flags.menuBgId = menuBgBox.Text end)
s:Button("Apply background", function() Setters.menuBgId(menuBgBox.Text); notify("Background updated") end)

s = tabSet:Section("left", "Danger zone")
s:Button("Unload (turn everything off)", function() unload() end)


local searchBox = new("TextBox", {
	Size = UDim2.new(1, -256, 0, 34), Position = UDim2.fromOffset(236, 44),
	BackgroundColor3 = Theme.off, BorderSizePixel = 0, PlaceholderText = "szukaj...",
	PlaceholderColor3 = Theme.dim, Text = "", TextColor3 = Theme.text,
	Font = Enum.Font.Gotham, TextSize = 13, ClearTextOnFocus = false,
	TextXAlignment = Enum.TextXAlignment.Left,
}, main)
new("UICorner", { CornerRadius = UDim.new(0, 8) }, searchBox)
stroke(searchBox, Theme.line, 1)
new("UIPadding", { PaddingLeft = UDim.new(0, 36) }, searchBox)
do
	local mag = new("Frame", {
		Position = UDim2.new(0, -26, 0.5, -7), Size = UDim2.fromOffset(10, 10), BackgroundTransparency = 1,
	}, searchBox)
	local ring = new("Frame", { Size = UDim2.fromOffset(10, 10), BackgroundTransparency = 1 }, mag)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, ring)
	new("UIStroke", { Color = Color3.fromRGB(105, 105, 112), Thickness = 1.5 }, ring)
	new("Frame", {
		Position = UDim2.fromOffset(8, 10), Size = UDim2.fromOffset(6, 2), Rotation = 45,
		BackgroundColor3 = Color3.fromRGB(105, 105, 112), BorderSizePixel = 0,
	}, mag)
end
searchBox:GetPropertyChangedSignal("Text"):Connect(function() applySearch(searchBox.Text) end)

new("TextButton", { Size = UDim2.fromOffset(0, 0), BackgroundTransparency = 1, Text = "", Modal = true }, main)

--========================================================
-- INPUT
--========================================================
local quickBinds = {
	{ "flyOn", "flyKey" }, { "noclip", "noclipKey" }, { "speedOn", "speedKey" },
	{ "espOn", "espKey" }, { "freecamOn", "freecamKey" }, { "thirdOn", "thirdKey" },
	{ "carFly", "carFlyKey" }, { "flingOn", "flingKey" }, { "spinOn", "spinKey" },
}

local configLoadUntil = 0
local QUICK_TOGGLE_FLAGS = {}
for _, qb in ipairs(quickBinds) do
	QUICK_TOGGLE_FLAGS[qb[1]] = true
end

local function applyConfigData(data, resetMissing)
	if type(data) ~= "table" then
		return false
	end
	if resetMissing then
		for flag, set in pairs(Setters) do
			if flag ~= "menuKey" and flag ~= "panicKey" and Defaults[flag] ~= nil and data[flag] == nil then
				local val = QUICK_TOGGLE_FLAGS[flag] and false or Defaults[flag]
				pcall(set, val)
			end
		end
	end
	for flag, value in pairs(data) do
		if flag ~= "menuKey" and flag ~= "panicKey" then
			local set = Setters[flag]
			if set then
				if QUICK_TOGGLE_FLAGS[flag] then
					pcall(set, false)
				else
					pcall(set, value)
				end
			end
		end
	end
	aimToggled = false
	if applyMenuBg then
		applyMenuBg()
	end
	configLoadUntil = os.clock() + 0.35
	return true
end


track(UIS.InputBegan:Connect(function(input, processed)
	if processed or capturing or os.clock() < configLoadUntil then return end

	if matchesBind(input, Flags.menuKey) then
		setMenuOpen(not main.Visible)
		return
	end
	if matchesBind(input, Flags.panicKey) then
		unload()
		return
	end

	if Flags.aimMode == "Toggle" and matchesBind(input, Flags.aimKey) then
		aimToggled = not aimToggled
	end

	X.input(input)

	for _, qb in ipairs(quickBinds) do
		if matchesBind(input, Flags[qb[2]]) then Setters[qb[1]](not Flags[qb[1]]) end
	end

	if Flags.ctpOn and matchesBind(input, Flags.ctpKey) then
		local hit = player:GetMouse().Hit; local root = getRoot(player.Character)
		if hit then
			if not X.teleportVehicle(hit.Position + Vector3.new(0, 5, 0)) and root then
				root.CFrame = CFrame.new(hit.Position + Vector3.new(0, 3, 0))
			end
		end
	end
end))

--========================================================
-- PĘTLE GŁÓWNE
--========================================================
track(RunService.Stepped:Connect(steppedStep))
track(RunService.Heartbeat:Connect(heartbeatStep))
track(RunService.RenderStepped:Connect(renderStep))

if DEFAULT_CONFIG ~= "" then
	local dataCfg = X.decodeConfigText(DEFAULT_CONFIG)
	if applyConfigData(dataCfg, false) then
		if applyMenuBg then applyMenuBg() end
	else
		warn("[Projekt HVH] DEFAULT_CONFIG is invalid or uses an incompatible version")
	end
end

notify("Projekt HVH v22.1 loaded - press " .. tostring(Flags.menuKey or "G"), 4)
print("[Projekt HVH] v22.1 loaded - press " .. tostring(Flags.menuKey or "G") .. " to toggle the menu")
