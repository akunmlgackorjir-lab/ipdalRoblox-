--[[
	ipdalcitv1 — Nokey Main Script (Roblox / Luau)
	Pemakaian:
		loadstring(game:HttpGet("URL_SCRIPT_KAMU"))()

	Semua fitur berjalan lokal di client:
	- Tanpa key, tanpa request ke server, tanpa watchdog.
	- Semua bagian dibungkus pcall supaya script tetap jalan walau ada fitur
	  yang tidak didukung executor.
]]

--------------------------------------------------------------------
-- 0. BERSIHKAN INSTANCE LAMA
--------------------------------------------------------------------
if type(_G) == "table" and type(_G.IPDALCIT_STOP) == "function" then
	pcall(_G.IPDALCIT_STOP)
end

local running = true
local connections = {}

local function track(conn)
	if conn then
		connections[#connections + 1] = conn
	end
	return conn
end

--------------------------------------------------------------------
-- 1. SERVICE & HELPER DASAR
--------------------------------------------------------------------
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local Workspace = workspace

local LP = Players.LocalPlayer

local function safeCall(fn, ...)
	local ok, result = pcall(fn, ...)
	if ok then
		return result
	end
	return nil
end

local function getCharacter(player)
	local char = player and player.Character
	if not char then
		return nil
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if hum and hrp then
		return char, hum, hrp
	end
	return nil
end

-- Enum filter raycast (nama baru & nama lama).
local RAY_EXCLUDE
pcall(function()
	RAY_EXCLUDE = Enum.RaycastFilterType.Exclude
end)
if not RAY_EXCLUDE then
	pcall(function()
		RAY_EXCLUDE = Enum.RaycastFilterType.Blacklist
	end)
end

-- Library Drawing (buat ESP Box / Line / Skeleton / FOV Circle).
-- Kalau executor tidak punya Drawing, script tetap jalan (pakai Highlight + Billboard).
local DrawingLib = nil
pcall(function()
	local lib = Drawing
	if type(lib) == "table" and lib.new then
		DrawingLib = lib
	end
end)

--------------------------------------------------------------------
-- 2. FLAGS (SEMUA STATE FITUR)
--------------------------------------------------------------------
local Flags = {
	-- VISUAL
	EspBox = false,
	EspLine = false,
	EspInfo = false,
	EspHealth = false,
	EspSkel = false,
	EspGlow = false,
	EspMaxDist = 800,
	Fullbright = false,
	-- AIM
	Aimbot = false,
	SilentAim = false,
	ShowFov = true,
	AimFOV = 150,
	AimSmooth = 4,
	AimPredict = 0,
	AimVisible = true,
	AimPart = "Head",
	-- GERAK
	SpeedOn = false,
	SpeedVal = 50,
	JumpOn = false,
	JumpVal = 100,
	InfJump = false,
	Fly = false,
	FlySpeed = 80,
	Noclip = false,
	AntiAfk = true,
	-- MISC
	ShowStats = false,
}

local refreshPlayerList, unload

--------------------------------------------------------------------
-- 3. WARNA & HELPER UI
--------------------------------------------------------------------
local COL_BG = Color3.fromRGB(14, 14, 16)
local COL_PANEL = Color3.fromRGB(22, 22, 25)
local COL_DIM = Color3.fromRGB(30, 30, 34)
local COL_LINE = Color3.fromRGB(50, 50, 54)
local COL_TEXT = Color3.fromRGB(242, 242, 244)
local COL_MUTED = Color3.fromRGB(150, 150, 156)
local COL_WHITE = Color3.fromRGB(242, 242, 244)

local FONT_B = Enum.Font.GothamBold
local FONT_M = Enum.Font.GothamMedium
local FONT_R = Enum.Font.Gotham

local function new(class, props, parent)
	local inst = Instance.new(class)
	for k, v in pairs(props or {}) do
		inst[k] = v
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

local function corner(inst, radius)
	return new("UICorner", { CornerRadius = UDim.new(0, radius) }, inst)
end

local function stroke(inst, color, thickness, transparency)
	return new("UIStroke", {
		Color = color or COL_LINE,
		Thickness = thickness or 1,
		Transparency = transparency or 0,
	}, inst)
end

--------------------------------------------------------------------
-- 4. FITUR: ESP
--------------------------------------------------------------------
local espData = {}

local function newDrawing(class)
	if not DrawingLib then
		return nil
	end
	local ok, obj = pcall(DrawingLib.new, class)
	if ok then
		return obj
	end
	return nil
end

local function removeDrawing(obj)
	if obj then
		pcall(function()
			if obj.Remove then
				obj:Remove()
			elseif obj.Destroy then
				obj:Destroy()
			end
		end)
	end
end

local function destroyESP(player)
	local d = espData[player]
	if not d then
		return
	end
	espData[player] = nil
	pcall(function()
		if d.highlight then
			d.highlight:Destroy()
		end
	end)
	pcall(function()
		if d.bb then
			d.bb:Destroy()
		end
	end)
	for _, obj in ipairs(d.drawings or {}) do
		removeDrawing(obj)
	end
end

local function hideDrawing(d)
	if d.box then
		d.box.Visible = false
	end
	if d.line then
		d.line.Visible = false
	end
	if d.skel then
		for _, ln in ipairs(d.skel) do
			ln.Visible = false
		end
	end
end

local function projectModelBounds(cam, model)
	local ok, cf, size = pcall(model.GetBoundingBox, model)
	if not ok or not cf or not size then
		return nil
	end
	if typeof(cf) == "Vector3" then
		cf = CFrame.new(cf)
	end

	local minX, minY = math.huge, math.huge
	local maxX, maxY = -math.huge, -math.huge

	for _, sx in ipairs({ -0.5, 0.5 }) do
		for _, sy in ipairs({ -0.5, 0.5 }) do
			for _, sz in ipairs({ -0.5, 0.5 }) do
				local world = cf:PointToWorldSpace(Vector3.new(sx * size.X, sy * size.Y, sz * size.Z))
				local sp, onScreen = cam:WorldToViewportPoint(world)
				if onScreen and sp.Z > 0 then
					if sp.X < minX then
						minX = sp.X
					end
					if sp.X > maxX then
						maxX = sp.X
					end
					if sp.Y < minY then
						minY = sp.Y
					end
					if sp.Y > maxY then
						maxY = sp.Y
					end
				end
			end
		end
	end

	if minX == math.huge then
		return nil
	end
	return { minX, minY, maxX - minX, maxY - minY }
end

local function skeletonLinks(char)
	local links = {}
	local function part(n)
		return char:FindFirstChild(n)
	end
	local function link(a, b)
		local pa, pb = part(a), part(b)
		if pa and pb then
			links[#links + 1] = { pa, pb }
		end
	end

	if part("UpperTorso") then
		-- R15
		link("Head", "UpperTorso")
		link("UpperTorso", "LowerTorso")
		link("UpperTorso", "LeftUpperArm")
		link("LeftUpperArm", "LeftLowerArm")
		link("LeftLowerArm", "LeftHand")
		link("UpperTorso", "RightUpperArm")
		link("RightUpperArm", "RightLowerArm")
		link("RightLowerArm", "RightHand")
		link("LowerTorso", "LeftUpperLeg")
		link("LeftUpperLeg", "LeftLowerLeg")
		link("LeftLowerLeg", "LeftFoot")
		link("LowerTorso", "RightUpperLeg")
		link("RightUpperLeg", "RightLowerLeg")
		link("RightLowerLeg", "RightFoot")
	else
		-- R6
		link("Head", "Torso")
		link("Torso", "Left Arm")
		link("Torso", "Right Arm")
		link("Torso", "Left Leg")
		link("Torso", "Right Leg")
	end
	return links
end

local function buildESP(player)
	if player == LP then
		return
	end
	destroyESP(player)

	local char = getCharacter(player)
	if not char then
		return
	end

	local data = { char = char, drawings = {} }

	-- Highlight (glow / outline)
	local okHl, hl = pcall(function()
		local h = Instance.new("Highlight")
		h.Name = "IPDALCIT_HL"
		h.Adornee = char
		h.FillColor = Color3.fromRGB(255, 255, 255)
		h.FillTransparency = 0.82
		h.OutlineColor = Color3.fromRGB(255, 255, 255)
		h.OutlineTransparency = 0
		pcall(function()
			h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		end)
		h.Enabled = false
		h.Parent = char
		return h
	end)
	if okHl and hl then
		data.highlight = hl
	end

	-- Billboard nama / jarak / health
	local head = char:FindFirstChild("Head")
	if head then
		local okBb, bb = pcall(function()
			local gui = Instance.new("BillboardGui")
			gui.Name = "IPDALCIT_BB"
			gui.Size = UDim2.fromOffset(160, 44)
			gui.StudsOffset = Vector3.new(0, 2.1, 0)
			gui.AlwaysOnTop = true
			gui.MaxDistance = 1000
			gui.Adornee = head
			gui.Enabled = false
			gui.Parent = head
			return gui
		end)
		if okBb and bb then
			data.bb = bb

			data.nameLbl = new("TextLabel", {
				Text = "",
				Position = UDim2.new(0, 0, 0, 0),
				Size = UDim2.new(1, 0, 0, 16),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Font = FONT_B,
				TextSize = 12,
				TextColor3 = COL_TEXT,
				TextStrokeTransparency = 0.6,
				TextXAlignment = Enum.TextXAlignment.Center,
			}, bb)

			data.subLbl = new("TextLabel", {
				Text = "",
				Position = UDim2.new(0, 0, 0, 15),
				Size = UDim2.new(1, 0, 0, 14),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Font = FONT_M,
				TextSize = 11,
				TextColor3 = COL_TEXT,
				TextStrokeTransparency = 0.6,
				TextXAlignment = Enum.TextXAlignment.Center,
			}, bb)

			local hpBg = new("Frame", {
				Position = UDim2.new(0.15, 0, 0, 31),
				Size = UDim2.new(0.7, 0, 0, 4),
				BackgroundColor3 = Color3.fromRGB(58, 58, 62),
				BorderSizePixel = 0,
				Visible = false,
			}, bb)
			data.hpBg = hpBg

			data.hpFill = new("Frame", {
				Size = UDim2.new(1, 0, 1, 0),
				BackgroundColor3 = Color3.fromRGB(72, 214, 140),
				BorderSizePixel = 0,
			}, hpBg)
		end
	end

	-- Drawing: box, line, skeleton
	if DrawingLib then
		local box = newDrawing("Square")
		if box then
			pcall(function()
				box.Color = COL_WHITE
				box.Thickness = 1
				box.Transparency = 0
				box.Filled = false
				box.Visible = false
			end)
			data.box = box
			data.drawings[#data.drawings + 1] = box
		end

		local line = newDrawing("Line")
		if line then
			pcall(function()
				line.Color = COL_WHITE
				line.Thickness = 1
				line.Transparency = 0
				line.Visible = false
			end)
			data.line = line
			data.drawings[#data.drawings + 1] = line
		end

		local links = skeletonLinks(char)
		data.skelLinks = links
		data.skel = {}
		for i = 1, #links do
			local ln = newDrawing("Line")
			if ln then
				pcall(function()
					ln.Color = COL_WHITE
					ln.Thickness = 1
					ln.Transparency = 0
					ln.Visible = false
				end)
				data.skel[i] = ln
				data.drawings[#data.drawings + 1] = ln
			end
		end
	end

	espData[player] = data
end

local function updateESP()
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	local vp = cam.ViewportSize
	local camPos = cam.CFrame.Position

	for player, d in pairs(espData) do
		local char = d.char
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local hrp = char and char:FindFirstChild("HumanoidRootPart")

		if not (char and hum and hrp and hum.Health > 0) then
			if d.highlight then
				d.highlight.Enabled = false
			end
			if d.bb then
				d.bb.Enabled = false
			end
			hideDrawing(d)
		else
			local dist = (hrp.Position - camPos).Magnitude
			local inRange = dist <= (Flags.EspMaxDist or 800)

			if d.highlight then
				d.highlight.Enabled = inRange and Flags.EspGlow == true
			end

			if d.bb then
				local want = inRange and (Flags.EspInfo or Flags.EspHealth)
				if d.bb.Enabled ~= want then
					d.bb.Enabled = want
				end
				if want then
					if d.nameLbl then
						d.nameLbl.Visible = Flags.EspInfo == true
						d.nameLbl.Text = player.DisplayName
					end
					if d.subLbl then
						d.subLbl.Visible = Flags.EspInfo or Flags.EspHealth
						local distText = ""
						if Flags.EspInfo then
							distText = string.format("%d studs", math.floor(dist + 0.5))
						end
						local hpText = ""
						if Flags.EspHealth then
							hpText = string.format("%d%%", math.floor(hum.Health / math.max(hum.MaxHealth, 1) * 100 + 0.5))
						end
						local sep = (distText ~= "" and hpText ~= "") and "  ·  " or ""
						d.subLbl.Text = distText .. sep .. hpText
					end
					if d.hpBg then
						d.hpBg.Visible = Flags.EspHealth == true
						if Flags.EspHealth and d.hpFill then
							local frac = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
							d.hpFill.Size = UDim2.new(frac, 0, 1, 0)
						end
					end
				end
			end

			local head = char:FindFirstChild("Head")
			local headPos = head and head.Position or (hrp.Position + Vector3.new(0, 1.5, 0))
			local sp, onScreen = cam:WorldToViewportPoint(headPos)

			if d.box then
				if inRange and Flags.EspBox then
					local bounds = projectModelBounds(cam, char)
					if bounds then
						d.box.Position = Vector2.new(bounds[1], bounds[2])
						d.box.Size = Vector2.new(bounds[3], bounds[4])
						d.box.Visible = true
					else
						d.box.Visible = false
					end
				else
					d.box.Visible = false
				end
			end

			if d.line then
				if inRange and Flags.EspLine and onScreen and sp.Z > 0 then
					d.line.From = Vector2.new(vp.X / 2, vp.Y)
					d.line.To = Vector2.new(sp.X, sp.Y)
					d.line.Visible = true
				else
					d.line.Visible = false
				end
			end

			if d.skel and d.skelLinks then
				local showSkel = inRange and Flags.EspSkel == true
				for i, link in ipairs(d.skelLinks) do
					local ln = d.skel[i]
					if ln then
						if showSkel then
							local a, aOn = cam:WorldToViewportPoint(link[1].Position)
							local b, bOn = cam:WorldToViewportPoint(link[2].Position)
							if aOn and bOn and a.Z > 0 and b.Z > 0 then
								ln.From = Vector2.new(a.X, a.Y)
								ln.To = Vector2.new(b.X, b.Y)
								ln.Visible = true
							else
								ln.Visible = false
							end
						else
							ln.Visible = false
						end
					end
				end
			end
		end
	end
end

--------------------------------------------------------------------
-- 5. FITUR: AIMBOT + SILENT AIM
--------------------------------------------------------------------
local currentAimPart = nil
local currentAimPos = nil
local holdUp = false
local holdDown = false

local function isPartVisible(part, cam, localChar)
	if not RAY_EXCLUDE then
		return true
	end
	local ok, result = pcall(function()
		local origin = cam.CFrame.Position
		local target = part.Position
		local params = RaycastParams.new()
		params.FilterType = RAY_EXCLUDE
		params.FilterDescendantsInstances = localChar and { localChar } or {}
		local hit = Workspace:Raycast(origin, target - origin, params)
		if not hit then
			return true
		end
		local hitChar = hit.Instance:FindFirstAncestorOfClass("Model")
		return hitChar == part.Parent or hit.Instance == part
	end)
	if ok then
		return result == true
	end
	return true
end

local function findTarget(fovRadius)
	local cam = Workspace.CurrentCamera
	if not cam then
		return nil, nil
	end
	local vp = cam.ViewportSize
	local center = Vector2.new(vp.X / 2, vp.Y / 2)
	local bestPart, bestPos, bestScore = nil, nil, math.huge
	local localChar = LP.Character

	for _, pl in ipairs(Players:GetPlayers()) do
		if pl ~= LP then
			local char = pl.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if char and hum and hum.Health > 0 then
				local part = char:FindFirstChild(Flags.AimPart)
				if not part then
					part = char:FindFirstChild("UpperTorso")
						or char:FindFirstChild("Torso")
						or char:FindFirstChild("Head")
						or char:FindFirstChild("HumanoidRootPart")
				end
				if part then
					local ok, sp = pcall(function()
						return cam:WorldToViewportPoint(part.Position)
					end)
					if ok and sp and sp.Z > 0 then
						local d = (Vector2.new(sp.X, sp.Y) - center).Magnitude
						if d <= fovRadius and d < bestScore then
							if (not Flags.AimVisible) or isPartVisible(part, cam, localChar) then
								bestScore = d
								bestPart = part
								bestPos = part.Position
							end
						end
					end
				end
			end
		end
	end

	return bestPart, bestPos
end

local function updateAim(dt)
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end

	if not (Flags.Aimbot or Flags.SilentAim) then
		currentAimPart = nil
		currentAimPos = nil
		return
	end

	local part, pos = findTarget(Flags.AimFOV or 150)
	currentAimPart = part
	currentAimPos = pos

	if Flags.Aimbot and part and pos then
		if Flags.AimPredict and Flags.AimPredict > 0 then
			local ok, vel = pcall(function()
				return part.AssemblyLinearVelocity
			end)
			if ok and vel then
				pos = pos + vel * (Flags.AimPredict / 100)
			end
		end

		local aimCF = CFrame.new(cam.CFrame.Position, pos)
		local smooth = math.max(1, Flags.AimSmooth or 1)
		cam.CFrame = cam.CFrame:Lerp(aimCF, math.clamp(1 / smooth, 0.02, 1))
	end
end

-- Silent aim lewat metamethod hook (kalau executor mendukung).
local originalIndex = nil
local hookInstalled = false
local silentMouse = nil

local function installSilentAimHook()
	if hookInstalled then
		return
	end
	if type(hookmetamethod) ~= "function" then
		return
	end

	local ok, mouse = pcall(function()
		return LP:GetMouse()
	end)
	if not ok or not mouse then
		return
	end
	silentMouse = mouse

	local wrapFn = function(fn)
		return fn
	end
	if type(newcclosure) == "function" then
		wrapFn = newcclosure
	end

	local hookFn = function(self, key)
		if Flags.SilentAim and currentAimPart and self == silentMouse then
			if key == "Hit" then
				return CFrame.new(currentAimPos)
			elseif key == "Target" then
				return currentAimPart
			end
		end
		if originalIndex then
			return originalIndex(self, key)
		end
		return nil
	end

	local okHook, old = pcall(hookmetamethod, game, "__index", wrapFn(hookFn))
	if okHook then
		originalIndex = old
		hookInstalled = true
	end
end

--------------------------------------------------------------------
-- 6. FITUR: GERAK
--------------------------------------------------------------------
local baseSpeedByChar = setmetatable({}, { __mode = "k" })
local baseJumpByChar = setmetatable({}, { __mode = "k" })
local noclipApplied = false
local flyBV = nil

local function applySpeedJump()
	local char, hum = getCharacter(LP)
	if not char or not hum then
		return
	end

	if Flags.SpeedOn then
		if not baseSpeedByChar[char] then
			baseSpeedByChar[char] = hum.WalkSpeed
		end
		if hum.WalkSpeed ~= Flags.SpeedVal then
			hum.WalkSpeed = Flags.SpeedVal
		end
	else
		local base = baseSpeedByChar[char]
		if base and hum.WalkSpeed ~= base then
			hum.WalkSpeed = base
		end
	end

	if Flags.JumpOn then
		if not baseJumpByChar[char] then
			baseJumpByChar[char] = { power = hum.JumpPower, usePower = hum.UseJumpPower }
		end
		hum.UseJumpPower = true
		if hum.JumpPower ~= Flags.JumpVal then
			hum.JumpPower = Flags.JumpVal
		end
	else
		local base = baseJumpByChar[char]
		if base then
			if hum.JumpPower ~= base.power then
				hum.JumpPower = base.power
			end
			hum.UseJumpPower = base.usePower
		end
	end
end

local function updateFly()
	local char, hum, hrp = getCharacter(LP)
	if not char or not hrp then
		if flyBV then
			pcall(function()
				flyBV:Destroy()
			end)
			flyBV = nil
		end
		return
	end

	if not Flags.Fly then
		if flyBV then
			pcall(function()
				flyBV:Destroy()
			end)
			flyBV = nil
		end
		return
	end

	if not flyBV or flyBV.Parent ~= hrp then
		if flyBV then
			pcall(function()
				flyBV:Destroy()
			end)
		end
		local ok, bv = pcall(function()
			local b = Instance.new("BodyVelocity")
			b.Name = "IPDALCIT_FLY"
			b.MaxForce = Vector3.new(1e6, 1e6, 1e6)
			b.Velocity = Vector3.zero
			b.Parent = hrp
			return b
		end)
		if ok then
			flyBV = bv
		end
	end
	if not flyBV then
		return
	end

	local cam = Workspace.CurrentCamera
	local cf = cam and cam.CFrame or CFrame.new()
	local dir = Vector3.zero

	if UserInputService:IsKeyDown(Enum.KeyCode.W) then
		dir = dir + cf.LookVector
	end
	if UserInputService:IsKeyDown(Enum.KeyCode.S) then
		dir = dir - cf.LookVector
	end
	if UserInputService:IsKeyDown(Enum.KeyCode.A) then
		dir = dir - cf.RightVector
	end
	if UserInputService:IsKeyDown(Enum.KeyCode.D) then
		dir = dir + cf.RightVector
	end
	if UserInputService:IsKeyDown(Enum.KeyCode.Space) then
		dir = dir + Vector3.new(0, 1, 0)
	end
	if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then
		dir = dir - Vector3.new(0, 1, 0)
	end
	if holdUp then
		dir = dir + Vector3.new(0, 1, 0)
	end
	if holdDown then
		dir = dir - Vector3.new(0, 1, 0)
	end

	local move = hum and hum.MoveDirection or Vector3.zero
	if move.Magnitude > 0.05 and dir.Magnitude < 0.1 then
		dir = Vector3.new(move.X, 0, move.Z)
	end

	local speed = Flags.FlySpeed or 80
	if dir.Magnitude > 0.01 then
		flyBV.Velocity = dir.Unit * speed
	else
		flyBV.Velocity = Vector3.zero
	end
end

local function updateNoclip()
	if Flags.Noclip then
		local char = LP.Character
		if not char then
			return
		end
		noclipApplied = true
		for _, d in ipairs(char:GetDescendants()) do
			if d:IsA("BasePart") and d.CanCollide then
				pcall(function()
					d.CanCollide = false
				end)
			end
		end
	elseif noclipApplied then
		noclipApplied = false
		local char = LP.Character
		if char then
			for _, d in ipairs(char:GetDescendants()) do
				if d:IsA("BasePart") and not d.CanCollide then
					pcall(function()
						d.CanCollide = true
					end)
				end
			end
		end
	end
end

local function teleportToPlayer(pl)
	if not pl or pl == LP then
		return
	end
	local _, _, myHrp = getCharacter(LP)
	local _, _, targetHrp = getCharacter(pl)
	if myHrp and targetHrp then
		pcall(function()
			myHrp.CFrame = targetHrp.CFrame + Vector3.new(0, 0, -3)
		end)
	end
end

--------------------------------------------------------------------
-- 7. FITUR: LINGKUNGAN (FULLBRIGHT)
--------------------------------------------------------------------
local savedLighting = nil

local function setFullbright(on)
	if on then
		if not savedLighting then
			savedLighting = {
				Ambient = Lighting.Ambient,
				OutdoorAmbient = Lighting.OutdoorAmbient,
				Brightness = Lighting.Brightness,
				FogEnd = Lighting.FogEnd,
				FogStart = Lighting.FogStart,
				GlobalShadows = Lighting.GlobalShadows,
			}
		end
		pcall(function()
			Lighting.Ambient = Color3.fromRGB(210, 210, 210)
			Lighting.OutdoorAmbient = Color3.fromRGB(210, 210, 210)
			Lighting.Brightness = 2
			Lighting.FogEnd = 100000
			Lighting.FogStart = 0
			Lighting.GlobalShadows = false
		end)
	else
		if savedLighting then
			pcall(function()
				Lighting.Ambient = savedLighting.Ambient
				Lighting.OutdoorAmbient = savedLighting.OutdoorAmbient
				Lighting.Brightness = savedLighting.Brightness
				Lighting.FogEnd = savedLighting.FogEnd
				Lighting.FogStart = savedLighting.FogStart
				Lighting.GlobalShadows = savedLighting.GlobalShadows
			end)
			savedLighting = nil
		end
	end
end

--------------------------------------------------------------------
-- 8. FOV CIRCLE & STATS
--------------------------------------------------------------------
local fovCircle = nil
if DrawingLib then
	fovCircle = newDrawing("Circle")
	if fovCircle then
		pcall(function()
			fovCircle.Thickness = 1
			fovCircle.Color = COL_WHITE
			fovCircle.Transparency = 0.45
			fovCircle.Filled = false
			fovCircle.NumSides = 64
			fovCircle.Visible = false
		end)
	end
end

local function updateFovCircle()
	if not fovCircle then
		return
	end
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	if Flags.ShowFov and (Flags.Aimbot or Flags.SilentAim) then
		local vp = cam.ViewportSize
		pcall(function()
			fovCircle.Position = Vector2.new(vp.X / 2, vp.Y / 2)
			fovCircle.Radius = Flags.AimFOV
			fovCircle.Visible = true
		end)
	else
		fovCircle.Visible = false
	end
end

local statsLabel = nil
local frameCount = 0
local fpsTimer = 0
local currentFps = 0
local pingValue = 0

local function updateStats(dt)
	frameCount = frameCount + 1
	fpsTimer = fpsTimer + dt
	if fpsTimer >= 0.5 then
		currentFps = math.floor(frameCount / fpsTimer + 0.5)
		frameCount = 0
		fpsTimer = 0
		local ok, ping = pcall(function()
			local Stats = game:GetService("Stats")
			return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
		end)
		if ok and type(ping) == "number" then
			pingValue = math.floor(ping + 0.5)
		end
	end

	if statsLabel then
		if Flags.ShowStats then
			statsLabel.Text = string.format("%d FPS  %d ms", currentFps, pingValue)
		else
			statsLabel.Text = ""
		end
	end
end

local function safeCopy(text)
	pcall(function()
		if type(setclipboard) == "function" then
			setclipboard(text)
		end
	end)
end

--------------------------------------------------------------------
-- 9. UI: WINDOW, TABS, WIDGET
--------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "ipdalcitv1_nokey"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.DisplayOrder = 999

local mounted = false
if type(gethui) == "function" then
	mounted = pcall(function()
		gui.Parent = gethui()
	end)
end
if not mounted or not gui.Parent then
	pcall(function()
		gui.Parent = game:GetService("CoreGui")
	end)
	if not gui.Parent then
		pcall(function()
			gui.Parent = LP:WaitForChild("PlayerGui")
		end)
	end
end

local W, H = 470, 300

local root = new("Frame", {
	Size = UDim2.fromOffset(W, H),
	Position = UDim2.new(0.5, 0, 0.5, 0),
	AnchorPoint = Vector2.new(0.5, 0.5),
	BackgroundColor3 = COL_BG,
	BorderSizePixel = 0,
}, gui)
corner(root, 14)
stroke(root, Color3.fromRGB(58, 58, 62), 1, 0.35)

local uiScale = new("UIScale", { Scale = 1 }, root)

local function fitScale()
	local cam = Workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(800, 600)
	local s = math.min((vp.X - 16) / W, (vp.Y - 16) / H)
	uiScale.Scale = math.clamp(s, 0.45, 1)
end
fitScale()
track(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	pcall(fitScale)
end))

-- Header
local header = new("Frame", {
	Size = UDim2.new(1, 0, 0, 40),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Active = true,
}, root)

new("TextLabel", {
	Text = "ipdalcitv1",
	Position = UDim2.fromOffset(14, 6),
	Size = UDim2.fromOffset(200, 18),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Font = FONT_B,
	TextSize = 15,
	TextColor3 = COL_TEXT,
	TextXAlignment = Enum.TextXAlignment.Left,
}, header)

new("TextLabel", {
	Text = "NOKEY HUB",
	Position = UDim2.fromOffset(14, 24),
	Size = UDim2.fromOffset(200, 12),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Font = FONT_M,
	TextSize = 9,
	TextColor3 = COL_MUTED,
	TextXAlignment = Enum.TextXAlignment.Left,
}, header)

statsLabel = new("TextLabel", {
	Text = "",
	Position = UDim2.new(1, -130, 0, 12),
	Size = UDim2.fromOffset(88, 16),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Font = FONT_M,
	TextSize = 10,
	TextColor3 = COL_MUTED,
	TextXAlignment = Enum.TextXAlignment.Right,
}, header)

new("Frame", {
	Size = UDim2.new(1, -24, 0, 1),
	Position = UDim2.fromOffset(12, 40),
	BackgroundColor3 = COL_LINE,
	BackgroundTransparency = 0.4,
	BorderSizePixel = 0,
}, root)

-- Tombol tutup (minimize)
local closeBtn = new("TextButton", {
	Text = "×",
	Position = UDim2.new(1, -34, 0, 8),
	Size = UDim2.fromOffset(24, 24),
	BackgroundColor3 = COL_DIM,
	BorderSizePixel = 0,
	Font = FONT_B,
	TextSize = 16,
	TextColor3 = COL_TEXT,
	AutoButtonColor = true,
	ZIndex = 6,
}, root)
corner(closeBtn, 12)

-- Tombol mengambang buat buka lagi window
local floatBtn = new("TextButton", {
	Text = "IC",
	Position = UDim2.new(0, 14, 0.5, -22),
	Size = UDim2.fromOffset(44, 44),
	BackgroundColor3 = COL_WHITE,
	BorderSizePixel = 0,
	Font = FONT_B,
	TextSize = 13,
	TextColor3 = COL_BG,
	Visible = false,
	AutoButtonColor = true,
}, gui)
corner(floatBtn, 22)

local function setWindowVisible(v)
	root.Visible = v == true
	floatBtn.Visible = not v
end

closeBtn.MouseButton1Click:Connect(function()
	setWindowVisible(false)
end)
floatBtn.MouseButton1Click:Connect(function()
	setWindowVisible(true)
end)

-- Drag window lewat header
do
	local dragging = false
	local startMouse = nil
	local startPos = nil

	header.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			startMouse = input.Position
			startPos = root.Position
		end
	end)

	track(UserInputService.InputChanged:Connect(function(input)
		if not dragging then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			local delta = input.Position - startMouse
			local s = uiScale.Scale or 1
			root.Position = UDim2.new(
				startPos.X.Scale,
				startPos.X.Offset + delta.X / s,
				startPos.Y.Scale,
				startPos.Y.Offset + delta.Y / s
			)
		end
	end))

	track(UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end))
end

-- Widget helpers
local function makeSection(parent, text)
	return new("TextLabel", {
		Text = text,
		Size = UDim2.new(1, -8, 0, 20),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Font = FONT_B,
		TextSize = 11,
		TextColor3 = COL_MUTED,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, parent)
end

local function makeNote(parent, text)
	return new("TextLabel", {
		Text = text,
		Size = UDim2.new(1, -8, 0, 34),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Font = FONT_R,
		TextSize = 10,
		TextColor3 = COL_MUTED,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
	}, parent)
end

local function makeToggle(parent, text, key, onChange)
	local row = new("TextButton", {
		Size = UDim2.new(1, -8, 0, 30),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
	}, parent)

	new("TextLabel", {
		Text = text,
		Position = UDim2.new(0, 2, 0, 0),
		Size = UDim2.new(1, -58, 1, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Font = FONT_M,
		TextSize = 12,
		TextColor3 = COL_TEXT,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, row)

	local sw = new("Frame", {
		Position = UDim2.new(1, -42, 0.5, -10),
		Size = UDim2.fromOffset(38, 20),
		BackgroundColor3 = Color3.fromRGB(48, 48, 52),
		BorderSizePixel = 0,
	}, row)
	corner(sw, 10)

	local knob = new("Frame", {
		Position = UDim2.new(0, 2, 0.5, -8),
		Size = UDim2.fromOffset(16, 16),
		BackgroundColor3 = Color3.fromRGB(235, 235, 238),
		BorderSizePixel = 0,
	}, sw)
	corner(knob, 8)

	local function refresh()
		local on = Flags[key] == true
		if on then
			sw.BackgroundColor3 = COL_WHITE
			knob.Position = UDim2.new(1, -18, 0.5, -8)
			knob.BackgroundColor3 = COL_BG
		else
			sw.BackgroundColor3 = Color3.fromRGB(48, 48, 52)
			knob.Position = UDim2.new(0, 2, 0.5, -8)
			knob.BackgroundColor3 = Color3.fromRGB(235, 235, 238)
		end
	end

	row.MouseButton1Click:Connect(function()
		Flags[key] = not (Flags[key] == true)
		refresh()
		if onChange then
			pcall(onChange, Flags[key])
		end
	end)

	refresh()
	return row
end

local function makeSlider(parent, text, key, minV, maxV, decimals, onChange)
	decimals = decimals or 0

	local row = new("Frame", {
		Size = UDim2.new(1, -8, 0, 42),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, parent)

	new("TextLabel", {
		Text = text,
		Position = UDim2.new(0, 2, 0, 0),
		Size = UDim2.new(1, -52, 0, 16),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Font = FONT_M,
		TextSize = 12,
		TextColor3 = COL_TEXT,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, row)

	local valLbl = new("TextLabel", {
		Text = "",
		Position = UDim2.new(1, -50, 0, 0),
		Size = UDim2.new(0, 50, 0, 16),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Font = FONT_B,
		TextSize = 12,
		TextColor3 = COL_TEXT,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, row)

	local sliderBar = new("TextButton", {
		Text = "",
		AutoButtonColor = false,
		Position = UDim2.new(0, 2, 0, 24),
		Size = UDim2.new(1, -4, 0, 6),
		BackgroundColor3 = Color3.fromRGB(48, 48, 52),
		BorderSizePixel = 0,
	}, row)
	corner(sliderBar, 3)

	local fill = new("Frame", {
		Size = UDim2.new(0, 0, 1, 0),
		BackgroundColor3 = COL_WHITE,
		BorderSizePixel = 0,
	}, sliderBar)
	corner(fill, 3)

	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.fromOffset(14, 14),
		BackgroundColor3 = COL_WHITE,
		BorderSizePixel = 0,
		ZIndex = 3,
		Active = true,
	}, sliderBar)
	corner(knob, 7)

	local function fmt(v)
		if decimals <= 0 then
			return tostring(math.floor(v + 0.5))
		end
		return string.format("%." .. decimals .. "f", v)
	end

	local function paint()
		local v = tonumber(Flags[key]) or minV
		local alpha = 0
		if maxV > minV then
			alpha = (v - minV) / (maxV - minV)
		end
		alpha = math.clamp(alpha, 0, 1)
		fill.Size = UDim2.new(alpha, 0, 1, 0)
		knob.Position = UDim2.new(alpha, 0, 0.5, 0)
		valLbl.Text = fmt(v)
	end

	local function setFromX(x)
		local abs = sliderBar.AbsolutePosition.X
		local width = sliderBar.AbsoluteSize.X
		if width <= 0 then
			return
		end
		local alpha = math.clamp((x - abs) / width, 0, 1)
		local v = minV + (maxV - minV) * alpha
		if decimals <= 0 then
			v = math.floor(v + 0.5)
		end
		Flags[key] = v
		paint()
		if onChange then
			pcall(onChange, v)
		end
	end

	local dragging = false
	local function startDrag(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			setFromX(input.Position.X)
		end
	end

	sliderBar.InputBegan:Connect(startDrag)
	knob.InputBegan:Connect(startDrag)

	track(UserInputService.InputChanged:Connect(function(input)
		if not dragging then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			setFromX(input.Position.X)
		end
	end))

	track(UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end))

	paint()
	return row
end

local function makeButton(parent, text, onClick)
	local btn = new("TextButton", {
		Size = UDim2.new(1, -8, 0, 30),
		BackgroundColor3 = COL_WHITE,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		Font = FONT_B,
		TextSize = 12,
		TextColor3 = COL_BG,
		Text = text,
	}, parent)
	corner(btn, 8)
	btn.MouseButton1Click:Connect(function()
		if onClick then
			pcall(onClick)
		end
	end)
	return btn
end

-- Pages
local function makePage()
	local sf = new("ScrollingFrame", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(104, 48),
		Size = UDim2.new(1, -112, 1, -56),
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 2,
		ScrollBarImageColor3 = Color3.fromRGB(110, 110, 116),
		Visible = false,
		ClipsDescendants = true,
	}, root)
	new("UIListLayout", {
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, sf)
	return sf
end

local pVisual = makePage()
local pAim = makePage()
local pGerak = makePage()
local pPlayer = makePage()
local pMisc = makePage()

local pages = { pVisual, pAim, pGerak, pPlayer, pMisc }

-- VISUAL
makeSection(pVisual, "ESP")
makeToggle(pVisual, "ESP Box", "EspBox")
makeToggle(pVisual, "ESP Line", "EspLine")
makeToggle(pVisual, "ESP Nama + Jarak", "EspInfo")
makeToggle(pVisual, "ESP Health", "EspHealth")
makeToggle(pVisual, "ESP Skeleton", "EspSkel")
makeToggle(pVisual, "ESP Highlight", "EspGlow")
makeSlider(pVisual, "Jarak Maks ESP", "EspMaxDist", 100, 2000, 0)
makeSection(pVisual, "LINGKUNGAN")
makeToggle(pVisual, "Fullbright", "Fullbright", function(on)
	setFullbright(on)
end)
if not DrawingLib then
	makeNote(pVisual, "Catatan: ESP Box, Line, Skeleton butuh executor yang mendukung Drawing. Di executor tanpa Drawing, pakai ESP Highlight + Nama/Jarak.")
end

-- AIM
makeSection(pAim, "AIM")
makeToggle(pAim, "Aimbot", "Aimbot")
makeToggle(pAim, "Silent Aim", "SilentAim")
makeToggle(pAim, "Tampilkan FOV Circle", "ShowFov")
makeSlider(pAim, "Radius FOV", "AimFOV", 40, 600, 0)
makeSlider(pAim, "Smoothness", "AimSmooth", 1, 20, 0)
makeSlider(pAim, "Prediction (%)", "AimPredict", 0, 100, 0)
makeToggle(pAim, "Cek Visibilitas", "AimVisible")

local aimPartBtn
aimPartBtn = makeButton(pAim, "Target: " .. Flags.AimPart, function()
	local order = { "Head", "UpperTorso", "HumanoidRootPart" }
	local idx = 1
	for i, v in ipairs(order) do
		if v == Flags.AimPart then
			idx = i
		end
	end
	idx = (idx % #order) + 1
	Flags.AimPart = order[idx]
	aimPartBtn.Text = "Target: " .. Flags.AimPart
end)

makeNote(pAim, "Aimbot mengunci target terdekat di dalam FOV selama toggle nyala. Silent Aim otomatis mati kalau executor tidak mendukung metamethod hook (tidak error).")

-- GERAK
makeSection(pGerak, "KECEPATAN")
makeToggle(pGerak, "Speed Hack", "SpeedOn")
makeSlider(pGerak, "Nilai Speed", "SpeedVal", 16, 400, 0)
makeToggle(pGerak, "Jump Boost", "JumpOn")
makeSlider(pGerak, "Nilai Jump", "JumpVal", 50, 500, 0)
makeToggle(pGerak, "Infinite Jump", "InfJump")

makeSection(pGerak, "GERAK LAIN")
makeToggle(pGerak, "Fly", "Fly")
makeSlider(pGerak, "Kecepatan Fly", "FlySpeed", 20, 300, 0)

do
	local row = new("Frame", {
		Size = UDim2.new(1, -8, 0, 30),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, pGerak)

	local upBtn = new("TextButton", {
		Text = "▲ Naik",
		Position = UDim2.new(0, 0, 0, 0),
		Size = UDim2.new(0.5, -3, 1, 0),
		BackgroundColor3 = COL_DIM,
		BorderSizePixel = 0,
		Font = FONT_B,
		TextSize = 11,
		TextColor3 = COL_TEXT,
		AutoButtonColor = false,
	}, row)
	corner(upBtn, 8)

	local downBtn = new("TextButton", {
		Text = "▼ Turun",
		Position = UDim2.new(0.5, 3, 0, 0),
		Size = UDim2.new(0.5, -3, 1, 0),
		BackgroundColor3 = COL_DIM,
		BorderSizePixel = 0,
		Font = FONT_B,
		TextSize = 11,
		TextColor3 = COL_TEXT,
		AutoButtonColor = false,
	}, row)
	corner(downBtn, 8)

	local function bindHold(btn, which)
		btn.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				if which == "up" then
					holdUp = true
				else
					holdDown = true
				end
			end
		end)
		btn.InputEnded:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				if which == "up" then
					holdUp = false
				else
					holdDown = false
				end
			end
		end)
	end

	bindHold(upBtn, "up")
	bindHold(downBtn, "down")
end

makeToggle(pGerak, "Noclip", "Noclip")
makeToggle(pGerak, "Anti AFK", "AntiAfk")
makeButton(pGerak, "Reset Karakter", function()
	local char, hum = getCharacter(LP)
	if char and hum then
		hum.Health = 0
	end
end)

-- PEMAIN
makeButton(pPlayer, "Refresh Daftar Pemain", function()
	if type(refreshPlayerList) == "function" then
		refreshPlayerList()
	end
end)

-- MISC
makeSection(pMisc, "INFO")
makeToggle(pMisc, "FPS / Ping", "ShowStats")
makeButton(pMisc, "Copy Job ID", function()
	safeCopy(tostring(game.JobId))
end)
makeButton(pMisc, "Copy Place ID", function()
	safeCopy(tostring(game.PlaceId))
end)
makeButton(pMisc, "Copy User ID", function()
	safeCopy(tostring(LP.UserId))
end)

makeSection(pMisc, "KONTROL")
makeButton(pMisc, "Matikan Script (Unload)", function()
	if type(unload) == "function" then
		unload()
	end
end)

-- Tab buttons
local tabButtons = {}
local TAB_NAMES = { "VISUAL", "AIM", "GERAK", "PEMAIN", "MISC" }

local function selectTab(idx)
	for i, p in ipairs(pages) do
		p.Visible = (i == idx)
	end
	for i, b in ipairs(tabButtons) do
		if i == idx then
			b.BackgroundColor3 = COL_WHITE
			b.TextColor3 = COL_BG
		else
			b.BackgroundColor3 = COL_DIM
			b.TextColor3 = COL_TEXT
		end
	end
end

for i, name in ipairs(TAB_NAMES) do
	local btn = new("TextButton", {
		Text = name,
		Position = UDim2.fromOffset(10, 48 + (i - 1) * 34),
		Size = UDim2.fromOffset(86, 28),
		BackgroundColor3 = COL_DIM,
		BorderSizePixel = 0,
		Font = FONT_B,
		TextSize = 10,
		TextColor3 = COL_TEXT,
		AutoButtonColor = false,
	}, root)
	corner(btn, 8)
	btn.MouseButton1Click:Connect(function()
		selectTab(i)
	end)
	tabButtons[i] = btn
end

selectTab(1)

--------------------------------------------------------------------
-- 10. DAFTAR PEMAIN (tab PEMAIN)
--------------------------------------------------------------------
local playerRows = {}

refreshPlayerList = function()
	for _, row in ipairs(playerRows) do
		pcall(function()
			row:Destroy()
		end)
	end
	playerRows = {}

	local order = 10
	for _, pl in ipairs(Players:GetPlayers()) do
		if pl ~= LP then
			order = order + 1
			local row = new("Frame", {
				Size = UDim2.new(1, -8, 0, 28),
				BackgroundColor3 = COL_DIM,
				BorderSizePixel = 0,
				LayoutOrder = order,
			}, pPlayer)
			corner(row, 8)

			new("TextLabel", {
				Text = pl.DisplayName .. " (@" .. pl.Name .. ")",
				Position = UDim2.fromOffset(10, 0),
				Size = UDim2.new(1, -70, 1, 0),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Font = FONT_M,
				TextSize = 11,
				TextColor3 = COL_TEXT,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
			}, row)

			local tp = new("TextButton", {
				Text = "TP",
				Position = UDim2.new(1, -56, 0.5, -11),
				Size = UDim2.fromOffset(48, 22),
				BackgroundColor3 = COL_WHITE,
				BorderSizePixel = 0,
				Font = FONT_B,
				TextSize = 11,
				TextColor3 = COL_BG,
				AutoButtonColor = true,
			}, row)
			corner(tp, 6)
			tp.MouseButton1Click:Connect(function()
				pcall(teleportToPlayer, pl)
			end)

			playerRows[#playerRows + 1] = row
		end
	end
end

--------------------------------------------------------------------
-- 11. UNLOAD
--------------------------------------------------------------------
unload = function()
	if not running then
		return
	end
	running = false

	for _, c in ipairs(connections) do
		pcall(function()
			c:Disconnect()
		end)
	end
	connections = {}

	pcall(setFullbright, false)

	if flyBV then
		pcall(function()
			flyBV:Destroy()
		end)
		flyBV = nil
	end

	pcall(function()
		local char, hum = getCharacter(LP)
		if char and hum then
			hum.WalkSpeed = 16
			hum.JumpPower = 50
			hum.UseJumpPower = true
		end
	end)

	if hookInstalled and originalIndex then
		pcall(function()
			hookmetamethod(game, "__index", originalIndex)
		end)
		hookInstalled = false
	end

	for pl, _ in pairs(espData) do
		destroyESP(pl)
	end

	removeDrawing(fovCircle)
	fovCircle = nil

	pcall(function()
		gui:Destroy()
	end)

	if type(_G) == "table" then
		_G.IPDALCIT_STOP = nil
	end
end

_G.IPDALCIT_STOP = unload

--------------------------------------------------------------------
-- 12. SETUP PEMAIN & EVENT
--------------------------------------------------------------------
local function setupPlayer(player)
	if player == LP then
		return
	end

	track(player.CharacterAdded:Connect(function()
		task.delay(0.15, function()
			if running then
				pcall(buildESP, player)
			end
		end)
	end))

	track(player.CharacterRemoving:Connect(function()
		pcall(destroyESP, player)
	end))

	if player.Character then
		pcall(buildESP, player)
	end
end

for _, pl in ipairs(Players:GetPlayers()) do
	setupPlayer(pl)
end

track(Players.PlayerAdded:Connect(function(pl)
	setupPlayer(pl)
	pcall(refreshPlayerList)
end))

track(Players.PlayerRemoved:Connect(function(pl)
	pcall(destroyESP, pl)
	pcall(refreshPlayerList)
end))

track(LP.CharacterAdded:Connect(function()
	task.wait(0.2)
	pcall(applySpeedJump)
end))

-- Infinite Jump
track(UserInputService.JumpRequest:Connect(function()
	if not Flags.InfJump then
		return
	end
	pcall(function()
		local _, hum = getCharacter(LP)
		if hum then
			hum:ChangeState(Enum.HumanoidStateType.Jumping)
		end
	end)
end))

-- Anti AFK
track(LP.Idled:Connect(function()
	if not Flags.AntiAfk then
		return
	end
	pcall(function()
		local vu = game:GetService("VirtualUser")
		vu:CaptureController()
		vu:ClickButton2(Vector2.new())
	end)
end))

-- Pasang hook silent aim (kalau bisa)
pcall(installSilentAimHook)

--------------------------------------------------------------------
-- 13. LOOP UTAMA
--------------------------------------------------------------------
task.spawn(function()
	while running do
		task.wait(0.15)
		if running then
			pcall(applySpeedJump)
		end
	end
end)

track(RunService.RenderStepped:Connect(function(dt)
	if not running then
		return
	end
	pcall(updateESP)
	pcall(updateAim, dt)
	pcall(updateFly)
	pcall(updateNoclip)
	pcall(updateFovCircle)
	pcall(updateStats, dt)
end))

pcall(refreshPlayerList)

-- Toast kecil tanda script sudah aktif
do
	local ok, _ = pcall(function()
		local head = LP.Character and LP.Character:FindFirstChild("Head")
		return head
	end)
	if ok then
		pcall(function()
			local guiToast = Instance.new("ScreenGui")
			guiToast.Name = "ipdalcitv1_toast"
			guiToast.ResetOnSpawn = false
			guiToast.IgnoreGuiInset = true
			guiToast.DisplayOrder = 1000
			local okMount = false
			if type(gethui) == "function" then
				okMount = pcall(function()
					guiToast.Parent = gethui()
				end)
			end
			if not okMount or not guiToast.Parent then
				pcall(function()
					guiToast.Parent = game:GetService("CoreGui")
				end)
			end
			if not guiToast.Parent then
				pcall(function()
					guiToast.Parent = LP:WaitForChild("PlayerGui")
				end)
			end

			local frame = Instance.new("Frame")
			frame.Size = UDim2.fromOffset(260, 40)
			frame.Position = UDim2.new(0.5, -130, 1, -80)
			frame.BackgroundColor3 = COL_PANEL
			frame.BorderSizePixel = 0
			frame.Parent = guiToast
			local c = Instance.new("UICorner")
			c.CornerRadius = UDim.new(0, 12)
			c.Parent = frame

			local lbl = Instance.new("TextLabel")
			lbl.Text = "ipdalcitv1 aktif — tanpa key"
			lbl.Size = UDim2.new(1, -20, 1, 0)
			lbl.Position = UDim2.fromOffset(10, 0)
			lbl.BackgroundTransparency = 1
			lbl.Font = FONT_B
			lbl.TextSize = 12
			lbl.TextColor3 = COL_TEXT
			lbl.TextXAlignment = Enum.TextXAlignment.Center
			lbl.Parent = frame

			task.delay(2.5, function()
				pcall(function()
					guiToast:Destroy()
				end)
			end)
		end)
	end
end

if type(_G) == "table" then
	_G.IPDALCIT_LOADED = true
end
