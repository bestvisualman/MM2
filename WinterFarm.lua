-- Winter Farm / WindUI
-- Only WindUI uses HTTP. Feature data stays under PulseHubOffline.
local function loadWindUI(host, game)
	local module = game:GetService("ReplicatedStorage"):FindFirstChild("WindUI")
	if module then
		local init = module:FindFirstChild("Init") or module
		if init:IsA("ModuleScript") then return host.require(init) end
	end
	local compile = assert(host.loadstring, "Install WindUI in ReplicatedStorage or enable loadstring")
	local source = game:HttpGet("https://raw.githubusercontent.com/Footagesus/WindUI/main/dist/main.lua")
	local chunk, message = compile(source)
	assert(chunk, message)
	return chunk()
end

local function makeControls(tab, context)
	local controls, section = {}, nil
	local sectionTitle = ""
	local settings = context.configuration.ctrl
	local function key(options)
		return sectionTitle .. "/" .. options.Text
	end

	function controls:Header(title)
		sectionTitle = title
		section = tab:Section({Title = title, Box = true, Opened = true})
	end

	function controls:Toggle(options)
		local name = key(options)
		local value = options.Default == true
		if not options.NoSave and type(settings[name]) == "boolean" then value = settings[name] end
		local function change(nextValue)
			if not context.isAlive() then return end
			value = nextValue == true
			if not options.NoSave then settings[name] = value end
			options.Callback(value)
			context.changed()
		end
		local widget = section:Toggle({Title = options.Text, Desc = options.Desc, Value = value, Callback = change})
		if options.Settings then options.Settings() end
		change(value)
		-- Existing feature code calls handle.Set(value) with no receiver.
		return {Set = function(enabled)
			if not context.isAlive() then return end
			widget:Set(enabled, false)
			change(enabled)
		end, Get = function() return value end}
	end

	function controls:Keybind(options)
		local name = key(options) .. " key"
		local initial = settings[name] or (options.Default and options.Default.Name) or "None"
		local binding = section:Keybind({
			Title = options.Text .. " key", Value = initial,
			Callback = function()
				if context.isAlive() and not context.inputService:GetFocusedTextBox() then options.Callback() end
			end,
		})
		-- WindUI calls Callback on key press. Read the assignment separately when saving.
		table.insert(context.bindings, function()
			settings[name] = binding.Value
			if options.OnBind then options.OnBind(context.environment.__pulseBindFromName(binding.Value)) end
		end)
	end

	function controls:ToggleKey(options)
		local handle = self:Toggle(options)
		self:Keybind({Text = options.Text, Default = options.Bind, OnBind = options.OnBind,
			Callback = function() handle.Set(not handle.Get()) end})
		return handle
	end

	function controls:Slider(options)
		local name = key(options)
		local value = math.clamp((not options.NoSave and tonumber(settings[name])) or tonumber(options.Default) or options.Min, options.Min, options.Max)
		local function change(nextValue)
			local number = tonumber(nextValue)
			if not number or not context.isAlive() then return end
			number = math.clamp(number, options.Min, options.Max)
			if not options.NoSave then settings[name] = number end
			options.Callback(number)
			context.changed()
		end
		section:Slider({Title = options.Text .. (options.Suffix or ""), Step = 10 ^ -(options.Decimals or 0),
			Value = {Min = options.Min, Max = options.Max, Default = value}, Callback = change})
		change(value)
	end

	function controls:Dropdown(options)
		local name = key(options)
		local labels, codes, values = {}, {}, {}
		for _, option in ipairs(options.Options) do
			local label = option.label or option.code
			if codes[label] then label ..= " (" .. option.code .. ")" end
			table.insert(values, label)
			labels[option.code], codes[label] = label, option.code
		end
		local label = labels[settings[name]] or labels[options.Default] or values[1]
		local function change(selected)
			local code = codes[selected]
			if code == nil or not context.isAlive() then return end
			settings[name] = code
			options.Callback(code)
			context.changed()
		end
		section:Dropdown({Title = options.Text, Desc = options.Desc, Values = values, Value = label, AllowNone = false, Callback = change})
		change(label)
	end

	function controls:Button(options)
		section:Button({Title = options.Text, Callback = function()
			if context.isAlive() then options.Callback() end
		end})
	end

	function controls:Input(options)
		section:Input({Title = options.Text, Desc = options.Desc, Placeholder = options.Placeholder, Value = options.Default,
			Callback = options.Callback})
	end

	function controls:Note(options)
		return section:Paragraph({Title = "Values", Desc = options.Text})
	end

	function controls:Grid()
		return {Card = function(_, options)
			local paragraph = section:Paragraph({Title = options.Name, Desc = tostring(options.Value)})
			local previous = options.Value
			return {Set = function(_, value)
				if context.isAlive() and value ~= previous then
					paragraph:SetDesc(tostring(value))
					previous = value
				end
			end}
		end}
	end
	return controls
end

local Configuration = {}
function Configuration.defaults()
	return {
		island = {x = 0.5, y = 0},
		hubIsland = {x = 0, y = 0.32},
		windButton = {x = 0, y = 0.32},
		antiFling = false, bombJumpKey = "",
		bhop = false, bhopKey = "", bhopPower = 5, bhopSound = true, bombJump = false,
		infJump = false, infJumpKey = "",
		invis = {on = false, key = ""},
		noclip = {on = false, key = ""},
		noclipCam = {on = false, key = ""},
		spin = {on = false, key = "", speed = 10},
		fly = {on = false, key = "", speed = 60, method = "Classic"},
		fakepos = {on = false, mode = "Orbit", rate = 6, amp = 3, face = true},
		xray = {on = false, strength = 0.7},
		farm = {method = "Under Map", speed = 21, fastSpeed = 24, tpSpeed = 25, tpDelay = 3,
			rejoin = true, zShoot = true, zKill = true, zFling = true},
		trade = {value = false},
	}
end

local OfflineFiles = {}
function OfflineFiles._pathKey(path)
	assert(type(path) == "string", "Local path must be a string")
	path = path:gsub("\\", "/"):gsub("^%./", "")
	assert(not path:find(":", 1, true) and path:sub(1, 1) ~= "/", "Absolute paths are unsupported")

	for part in path:gmatch("[^/]+") do
		assert(part ~= "..", "Parent paths are unsupported")
	end

	return path
end

function OfflineFiles._physicalPath(path)
	return "PulseHubOffline/" .. OfflineFiles._pathKey(path)
end

function OfflineFiles._makeFolders(host, path)
	if not host.makefolder then
		return
	end

	local current = ""

	for part in path:gmatch("([^/]+)/") do
		current = current == "" and part or current .. "/" .. part

		if not host.isfolder or not host.isfolder(current) then
			pcall(host.makefolder, current)
		end
	end
end

local function createEnvironment(host, game, diagnostics)
	local shared = type(host.getgenv) == "function" and host.getgenv() or host
	local environment = {game = game}
	for name in string.gmatch([[
		pcall typeof os task tick require debug Enum Instance Color3 Vector2 Vector3 UDim UDim2 Font
		CFrame OverlapParams RaycastParams DateTime UserSettings getfpscap setfpscap
		getgc islclosure hookfunction firetouchinterest sethiddenproperty
	]], "%S+") do
		environment[name] = host[name] or shared[name]
	end
	environment.getgenv = function() return environment end
	environment.request = function()
		diagnostics.blocked.webhook = true
		return {Success = false, StatusCode = 503, Body = ""}
	end
	local folders = {makefolder = host.makefolder or shared.makefolder, isfolder = host.isfolder or shared.isfolder}
	for _, name in {"readfile", "writefile", "isfile", "isfolder", "makefolder"} do
		local method = host[name] or shared[name]
		if type(method) == "function" then
			environment[name] = function(path, ...)
				local full = OfflineFiles._physicalPath(path)
				if name == "writefile" or name == "makefolder" then
					OfflineFiles._makeFolders(folders, full)
				end
				return method(full, ...)
			end
		end
	end
	if not environment.isfile and environment.readfile then
		environment.isfile = function(path)
			local ok, value = pcall(environment.readfile, path)
			return ok and type(value) == "string"
		end
	end
	return environment
end

local function loadSettings(environment, http)
	local settings = Configuration.defaults()
	settings.ctrl = {}
	if not environment.readfile then return settings end
	for _, file in {"OnyxWindUI.json", "PulseHubMM2_config.json", "PulseHubMM2_config.bak.json"} do
		local ok, data = pcall(function()
			if not environment.isfile or environment.isfile(file) then return http:JSONDecode(environment.readfile(file)) end
		end)
		if ok and type(data) == "table" then
			for key, default in settings do
				local value = data[key]
				if type(value) ~= type(default) or key == "ctrl" then continue end
				if type(default) == "table" then
					for field, item in value do
						if default[field] == nil or type(default[field]) == type(item) then default[field] = item end
					end
				else
					settings[key] = value
				end
			end
			for _, key in {"optim", "boxes", "ctrl"} do
				if type(data[key]) == "table" and (key ~= "ctrl" or file == "OnyxWindUI.json") then
					settings[key] = data[key]
				end
			end
			break
		end
	end
	settings.invis.on = false
	local reserved = {W = true, A = true, S = true, D = true, Up = true, Down = true,
		Left = true, Right = true, Space = true}
	for _, name in {"bhopKey", "bombJumpKey", "infJumpKey"} do
		if reserved[settings[name]] then settings[name] = "" end
	end
	for _, group in {settings.fly, settings.spin, settings.invis} do
		if reserved[group.key] then group.key = "" end
	end
	return settings
end

local InputBindings = {}

function InputBindings.install(environment)
	local globals = environment.getgenv()
	local enum = environment.Enum
	local mouse = {
		MouseButton1 = enum.UserInputType.MouseButton1,
		MouseButton2 = enum.UserInputType.MouseButton2,
		MouseButton3 = enum.UserInputType.MouseButton3,
	}
	globals.__pulseBindFromName = function(name)
		if type(name) ~= "string" or name == "" then return nil end
		if mouse[name] then return mouse[name] end

		local ok, key = pcall(function() return enum.KeyCode[name] end)
		if ok and environment.typeof(key) == "EnumItem" then return key end
		return nil
	end
end

local Movement = {}

function Movement.install(context)
	local environment = context.environment
	local settings = context.configuration
	local section = context.section

	context.connect(context.inputService.JumpRequest, function()
		if not settings.infJump then return end

		local character = context.player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not humanoid or humanoid.Health <= 0 then return end

		pcall(function() humanoid:ChangeState(environment.Enum.HumanoidStateType.Jumping) end)
	end)

	section:ToggleKey({
		Text = "Infinite Jumps", Default = context.defaults.infJump,
		Bind = environment.getgenv().__pulseBindFromName(settings.infJumpKey or ""),
		Callback = function(enabled) settings.infJump = not not enabled end,
		OnBind = function(key) settings.infJumpKey = key and key.Name or "" end,
	})
	section:Toggle({
		Text = "Anti-Fling", Desc = "Preference only in this build.", Default = context.defaults.antiFling,
		Callback = function(enabled) settings.antiFling = not not enabled end,
	})
end

function Movement.installNoclip(context)
	local environment = context.environment
	local settings = context.configuration.noclip
	local saved, parts = {}, {}
	local character, changed, refreshedAt = nil, false, 0
	local listeners = {}

	local function collect(model)
		local result, seen = {}, {}
		local function add(part)
			if not part or seen[part] then return end
			seen[part] = true
			table.insert(result, part)
		end
		for _, part in ipairs(model:GetDescendants()) do
			if part:IsA("BasePart") then add(part) end
		end
		local root = model:FindFirstChild("HumanoidRootPart")
		if root then
			local ok, connected = pcall(function() return root:GetConnectedParts(true) end)
			if ok and type(connected) == "table" then
				for _, part in ipairs(connected) do add(part) end
			end
		end
		for _, name in ipairs({"DisplayRefKnife", "DisplayRefGun"}) do
			local reference = model:FindFirstChild(name)
			local item = reference and reference:IsA("ObjectValue") and reference.Value
			if item and item.Parent then
				if item:IsA("BasePart") then add(item) end
				for _, part in ipairs(item:GetDescendants()) do
					if part:IsA("BasePart") then add(part) end
				end
			end
		end
		return result
	end
	local function restore()
		for part, value in pairs(saved) do
			if part.Parent then pcall(function() part.CanCollide = value end) end
			saved[part] = nil
		end
	end
	local globals = environment.getgenv()
	globals.__pulseNoclipParts = collect
	context.connect(context.runService.Stepped, function()
		if not settings.on then return end
		local current = context.player.Character
		if not current then return end

		local now = environment.os.clock()
		if current ~= character or changed or now - refreshedAt > 1 then
			if current ~= character then
				character = current
				for _, listener in ipairs(listeners) do pcall(function() listener:Disconnect() end) end
				listeners = {
					context.connect(current.DescendantAdded, function() changed = true end),
					context.connect(current.DescendantRemoving, function() changed = true end),
				}
			end
			changed, refreshedAt = false, now
			parts = collect(current)
		end

		for _, part in ipairs(parts) do
			if part.CanCollide then
				if saved[part] == nil then saved[part] = true end
				part.CanCollide = false
			end
		end
	end)
	local toggle = context.section:ToggleKey({Text = "No Clip", Default = context.defaults.noclip.on,
		Bind = globals.__pulseBindFromName(settings.key or ""), Callback = function(enabled)
			settings.on = not not enabled
			if not enabled then restore() end
		end, OnBind = function(key) settings.key = key and key.Name or "" end})
	globals.__pulseSetNoclip = function(enabled)
		enabled = not not enabled
		if toggle and toggle.Set then
			pcall(toggle.Set, enabled)
			return
		end
		settings.on = enabled
		if not enabled then restore() end
	end
	globals.__pulseGetNoclip = function() return not not settings.on end

	return function()
		settings.on = false
		restore()
	end
end

function Movement.installCameraNoclip(context)
	local environment = context.environment
	local globals = environment.getgenv()
	local configuration = context.configuration
	if type(configuration.noclipCam) ~= "table" then configuration.noclipCam = {on = false, key = ""} end
	local settings = configuration.noclipCam
	local state = rawget(globals, "__pulseNoclipCam")
	if type(state) ~= "table" then
		state = {on = false, hooked = false}
		globals.__pulseNoclipCam = state
	end
	local previousMode

	local function findPopper()
		local scripts = context.player:FindFirstChild("PlayerScripts")
		local playerModule = scripts and scripts:FindFirstChild("PlayerModule")
		local camera = playerModule and playerModule:FindFirstChild("CameraModule")
		local zoom = camera and camera:FindFirstChild("ZoomController")
		local module = zoom and zoom:FindFirstChild("Popper")
		if not module then return nil end

		if type(environment.getgc) == "function" then
			local source = module:GetFullName()
			for _, callback in ipairs(environment.getgc(false)) do
				if type(callback) ~= "function" or type(environment.islclosure) == "function" and not environment.islclosure(callback) then
					continue
				end

				local ok, path, arguments = pcall(environment.debug.info, callback, "sa")
				if ok and type(path) == "string" and (path == source or path:sub(-#module.Name - 1) == "." .. module.Name)
					and arguments == 3 then
					local name = environment.debug.info(callback, "n")
					if not name or name == "" or string.lower(name) == "popper" then return callback end
				end
			end
		end

		local ok, callback = pcall(environment.require, module)
		if ok and type(callback) == "function" then return callback end
		return nil
	end
	local function installHook()
		if state.hooked then return true end
		if type(environment.hookfunction) ~= "function" then return false end
		local popper = findPopper()
		if not popper then return false end

		local original
		local ok = pcall(function()
			original = environment.hookfunction(popper, function(origin, distance, focus)
				local current = rawget(globals, "__pulseNoclipCam")
				if current and current.on and current.mode == "hook" and type(distance) == "number" then
					return distance
				end
				return original(origin, distance, focus)
			end)
		end)
		if not ok or not original then return false end
		state.hooked = true
		return true
	end
	local function setEnabled(enabled)
		state.on = not not enabled
		if state.on then
			if installHook() then
				state.mode = "hook"
				return
			end
			state.mode = "invisicam"
			pcall(function()
				if previousMode == nil then previousMode = context.player.DevCameraOcclusionMode end
				context.player.DevCameraOcclusionMode = environment.Enum.DevCameraOcclusionMode.Invisicam
			end)
			return
		end

		if state.mode == "invisicam" and previousMode ~= nil then
			pcall(function() context.player.DevCameraOcclusionMode = previousMode end)
			previousMode = nil
		end
		state.mode = nil
	end

	context.section:ToggleKey({Text = "No Clip Camera", Default = context.defaults.noclipCam and context.defaults.noclipCam.on,
		Bind = globals.__pulseBindFromName(settings.key or ""), Callback = function(enabled)
			settings.on = not not enabled
			setEnabled(settings.on)
		end, OnBind = function(key) settings.key = key and key.Name or "" end})
	return function() setEnabled(false) end
end

function Movement.installAntiCoin(context)
	local environment = context.environment
	local globals, workspace = environment.getgenv(), context.workspace
	local info = {n = 0, leaks = 0, strict = false}
	local coins = setmetatable({}, {__mode = "k"})
	local characterParts = setmetatable({}, {__mode = "k"})
	local enabled = false
	globals.__pulseAntiCoinInfo, globals.__pulseAntiCoin = info, false

	local function blockCoin(part)
		if not part:IsA("BasePart") then return end
		if coins[part] == nil then coins[part] = part.CanTouch end
		if part.CanTouch then
			part.CanTouch = false
			info.n += 1
		end
	end
	local function scanCoins()
		for _, map in ipairs(workspace:GetChildren()) do
			local container = map:FindFirstChild("CoinContainer")
			if container then
				for _, part in ipairs(container:GetChildren()) do pcall(blockCoin, part) end
			end
		end
	end
	local function blockCharacter()
		local character = context.player.Character
		if not character then return end
		for _, part in ipairs(character:GetChildren()) do
			if part:IsA("BasePart") then
				if characterParts[part] == nil then characterParts[part] = part.CanTouch end
				if part.CanTouch then pcall(function() part.CanTouch = false end) end
			end
		end
	end
	local function restore()
		for part, original in pairs(coins) do
			if part.Parent then pcall(function() part.CanTouch = original end) end
			coins[part] = nil
		end
		for part, original in pairs(characterParts) do
			if part.Parent then pcall(function() part.CanTouch = original end) end
			characterParts[part] = nil
		end
		info.strict = false
	end
	local function setEnabled(value)
		enabled = not not value
		globals.__pulseAntiCoin = enabled
		if enabled then pcall(scanCoins) else restore() end
	end
	info.set = setEnabled
	context.connect(workspace.DescendantAdded, function(part)
		if enabled and part.Parent and part.Parent.Name == "CoinContainer" then pcall(blockCoin, part) end
	end)
	context.connect(context.player.CharacterAdded, function()
		if not enabled or not info.strict then return end
		environment.task.wait(0.5)
		pcall(blockCharacter)
	end)
	environment.task.spawn(function()
		local gameplay
		while context.isAlive() and not gameplay do
			local remotes = context.storage:FindFirstChild("Remotes")
			gameplay = remotes and remotes:FindFirstChild("Gameplay")
			if not gameplay then environment.task.wait(1) end
		end
		local collected = gameplay and gameplay:FindFirstChild("CoinCollected")
		if not collected then return end
		context.connect(collected.OnClientEvent, function()
			if not enabled then return end
			info.leaks += 1
			if info.strict then return end
			info.strict = true
			pcall(blockCharacter)
			pcall(function()
				context.window:Notify({Title = ("Anti Coin"),
					Text = ("Coin leaked, strict mode on"), Kind = "error", Duration = 3})
			end)
		end)
	end)
	environment.task.spawn(function()
		while context.isAlive() do
			environment.task.wait(0.5)
			if enabled then
				pcall(scanCoins)
				if info.strict then pcall(blockCharacter) end
			end
		end
	end)
	context.section:Toggle({Text = "Anti Coin", Default = false, Callback = setEnabled})
	return function() setEnabled(false) end
end

function Movement.installBombJump(context)
	local environment = context.environment
	local globals = environment.getgenv()
	local settings, player = context.configuration, context.player
	local busy = false

	local function jump()
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not humanoid or not root or humanoid.Health <= 0 then return end

		local power = humanoid.UseJumpPower == false
			and math.sqrt(2 * (context.workspace.Gravity or 196.2) * math.max(humanoid.JumpHeight or 7.2, 1))
			or math.max(humanoid.JumpPower or 50, 50)
		globals.__pulseBombJumpUntil = math.max(tonumber(globals.__pulseBombJumpUntil) or 0, environment.os.clock() + 1.5)
		local velocity = root.AssemblyLinearVelocity
		root.AssemblyLinearVelocity = environment.Vector3.new(velocity.X, power, velocity.Z)
		pcall(function() humanoid:ChangeState(environment.Enum.HumanoidStateType.Jumping) end)
	end
	local function findBomb()
		local character = player.Character
		local bomb = character and character:FindFirstChild("FakeBomb")
		if bomb then return bomb end
		local backpack = player:FindFirstChild("Backpack")
		if not backpack then return nil end
		local toys = backpack:FindFirstChild("Toys")
		return toys and toys:FindFirstChild("FakeBomb") or backpack:FindFirstChild("FakeBomb")
	end
	local function equip()
		local character = player.Character
		if not character or not character:FindFirstChildOfClass("Humanoid") then return nil end
		local bomb = character:FindFirstChild("FakeBomb") or findBomb()
		if not bomb then return nil end
		pcall(function() bomb.Parent = character end)
		environment.task.wait(0.08)
		bomb = character:FindFirstChild("FakeBomb") or bomb
		pcall(function()
			local handle = bomb:FindFirstChild("Handle")
			local hand = character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
			if not handle or not hand or hand:FindFirstChild("RightGrip") then return end
			handle.Anchored = false
			local weld = environment.Instance.new("Weld")
			weld.Name, weld.Part0, weld.Part1 = "RightGrip", hand, handle
			weld.C0 = hand.Name == "RightHand" and environment.CFrame.new(0, -0.1, 0)
				or environment.CFrame.new(0, -1, 0) * environment.CFrame.Angles(-math.pi / 2, 0, 0)
			weld.C1, weld.Parent = bomb.Grip, hand
		end)
		return bomb.Parent == character and bomb or nil
	end
	local function throw(position)
		local bomb = equip()
		local remote = bomb and bomb:FindFirstChild("Remote")
		if not remote then return false end
		globals.__pulseBombJumpUntil = math.max(tonumber(globals.__pulseBombJumpUntil) or 0, environment.os.clock() + 2)
		pcall(function() remote:FireServer(environment.CFrame.new(position), 50) end)
		return true
	end
	local function watch(character)
		local function watchTool(tool)
			if tool.Name == "FakeBomb" and tool:IsA("Tool") then
				context.connect(tool.Activated, function() if settings.bombJump then jump() end end)
			end
		end
		for _, child in ipairs(character:GetChildren()) do watchTool(child) end
		context.connect(character.ChildAdded, watchTool)
	end
	if player.Character then watch(player.Character) end
	context.connect(player.CharacterAdded, function(character)
		environment.task.wait(0.3)
		watch(character)
	end)
	globals.__pulseAutoBombJump = function()
		if busy then return end
		busy = true
		environment.task.spawn(function()
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if root then
				equip()
				environment.task.wait(0.1)
				jump()
				environment.task.wait(0.12)
				throw(root.Position - environment.Vector3.new(0, 2.5, 0))
				environment.task.wait(0.22)
				jump()
			end
			busy = false
		end)
	end
	context.section:Toggle({Text = "Bomb Jump", Default = context.defaults.bombJump,
		Callback = function(enabled) settings.bombJump = not not enabled end, Settings = function()
			local key = globals.__pulseBindFromName(settings.bombJumpKey)
			context.section:Keybind({Text = "Bomb Jump", Default = key,
				OnBind = function(value) settings.bombJumpKey = value and value.Name or "" end,
				Callback = function()
					if globals.__pulseAutoBombJump then globals.__pulseAutoBombJump() end
				end})
		end})
end

function Movement.installInvisibility(context)
	local environment = context.environment
	local globals, player = environment.getgenv(), context.player
	local runService, workspace = context.runService, context.workspace
	local active, pending, humanoid, root = false, false, nil, nil
	local parts, heartbeat, lastReal, renderReal, ghostPosition = {}, nil, nil, nil, nil
	local groundedOffset, nudging, nudgeUntil, nudgeConnection = false, false, 0, nil
	local raycastParams, raycastCharacter

	local function nudge(duration)
		nudgeUntil = math.max(nudgeUntil, environment.os.clock() + (duration or 0.5))
		if nudgeConnection then return end
		nudgeConnection = context.connect(runService.Stepped, function()
			if environment.os.clock() > nudgeUntil or not humanoid or not root or not root.Parent or humanoid.Health <= 0 then
				if nudgeConnection then pcall(function() nudgeConnection:Disconnect() end) end
				nudgeConnection = nil
				return
			end
			if humanoid.MoveDirection.Magnitude > 0.01 then return end
			nudging = not nudging
			pcall(function()
				root.CFrame = root.CFrame * environment.CFrame.new(0, nudging and 0.03 or -0.03, 0)
					* environment.CFrame.Angles(0, nudging and 0.01 or -0.01, 0)
			end)
		end)
	end
	local function refreshCharacter()
		local character = player.Character
		if not character then
			humanoid, root, parts = nil, nil, {}
			return
		end
		humanoid, root, parts = character:FindFirstChildOfClass("Humanoid"), character:FindFirstChild("HumanoidRootPart"), {}
		for _, part in ipairs(character:GetDescendants()) do
			if part:IsA("BasePart") and part.Transparency == 0 then
				local near = part.Name == "Head" or part.Parent ~= nil and part.Parent:IsA("Accessory") or false
				table.insert(parts, {part = part, near = near})
			end
		end
	end
	local function transparency(enabled)
		pcall(function()
			for _, item in ipairs(parts) do
				if item.part and item.part.Parent then item.part.LocalTransparencyModifier = enabled and 0.5 or 0 end
			end
		end)
	end
	local function firstPerson()
		local camera = workspace.CurrentCamera
		if not camera then return false, nil end
		local position = camera.CFrame.Position
		if player.CameraMode == environment.Enum.CameraMode.LockFirstPerson then return true, position end
		local character = player.Character
		local head = character and character:FindFirstChild("Head")
		return head ~= nil and (head.Position - position).Magnitude < 1.5 or false, position
	end
	local function unbind()
		pcall(function() runService:UnbindFromRenderStep("PulseInvisRestore") end)
		pcall(function() runService:UnbindFromRenderStep("PulseInvisGhost") end)
	end
	local function stop()
		if not active then return end
		active, pending = false, false
		pcall(function() if globals.__pulseInvis then globals.__pulseInvis.active, globals.__pulseInvis.real = false, nil end end)
		if heartbeat then
			pcall(function() heartbeat:Disconnect() end)
			heartbeat = nil
		end
		unbind()
		transparency(false)
		if root and root.Parent then
			local target = lastReal or root.CFrame
			pcall(function() root.CFrame = target end)
			pcall(function() root.AssemblyLinearVelocity = environment.Vector3.new(0, 0, 0) end)
			pcall(function() root.AssemblyAngularVelocity = environment.Vector3.new(0, 0, 0) end)
			nudge(0.5)
		end
	end
	local function start()
		if active then return end
		refreshCharacter()
		if not humanoid or not root then return end
		active, pending = true, false
		transparency(true)
		heartbeat = context.connect(runService.Heartbeat, function()
			if not active then return end
			local valid = humanoid and root and root.Parent
			if not valid or root.Parent ~= player.Character or humanoid.Health <= 0 then
				if globals.__pulseInvis then globals.__pulseInvis.active, globals.__pulseInvis.real = false, nil end
				return
			end
			pcall(function()
				local revert = rawget(globals, "__pulseAfRevert")
				if revert then pcall(revert) end
				local moving = humanoid.MoveDirection.Magnitude > 0.01
				if not raycastParams then
					raycastParams = environment.RaycastParams.new()
					raycastParams.FilterType = environment.Enum.RaycastFilterType.Exclude
				end
				local character = player.Character
				if raycastCharacter ~= character then
					raycastCharacter = character
					raycastParams.FilterDescendantsInstances = {character}
				end
				local grounded = workspace:Raycast(root.Position, environment.Vector3.new(0, -5, 0), raycastParams) ~= nil
				local info = globals.__pulseInvis or {}
				info.active, info.grounded = true, grounded
				globals.__pulseInvis = info
				local real, offset = root.CFrame, -200000
				if grounded and not moving then
					groundedOffset = not groundedOffset
					if groundedOffset then offset = -199999.5 end
				end
				renderReal, lastReal = real, real
				info.real, info.realAt = real, environment.os.clock()
				if (tonumber(globals.__pulseInvisPause) or 0) > environment.os.clock() then return end
				root.CFrame = real * environment.CFrame.new(0, offset, 0)
				ghostPosition, pending = root.Position, true
			end)
		end)
		pcall(function()
			context.bindRender("PulseInvisRestore", environment.Enum.RenderPriority.Camera.Value - 1, function()
				if pending and root and root.Parent and renderReal then
					if not ghostPosition or (root.Position - ghostPosition).Magnitude < 2 then
						pcall(function() root.CFrame = renderReal end)
					end
					pending = false
				end
			end)
		end)
		nudge(0.5)
		pcall(function()
			context.bindRender("PulseInvisGhost", environment.Enum.RenderPriority.Camera.Value + 1, function()
				if not active then return end
				local first, cameraPosition = firstPerson()
				pcall(function()
					for _, item in ipairs(parts) do
						local part = item.part
						if part and part.Parent then
							local alpha = 0.5
							if first then
								if item.near then
									alpha = 1
								else
									local distance = cameraPosition and (part.Position - cameraPosition).Magnitude or 99
									if distance < 1.2 then alpha = 1 end
									if distance >= 1.2 and distance < 2.4 then alpha = math.max(0.5, 1 - (distance - 1.2) / 1.2) end
								end
							end
							part.LocalTransparencyModifier = alpha
						end
					end
				end)
			end)
		end)
	end
	context.connect(player.CharacterAdded, function()
		local enabled = not not context.configuration.invis.on
		active, pending = false, false
		if heartbeat then
			pcall(function() heartbeat:Disconnect() end)
			heartbeat = nil
		end
		unbind()
		environment.task.spawn(function()
			local character = player.Character
			if character then
				pcall(function() character:WaitForChild("HumanoidRootPart", 8) end)
				pcall(function() character:WaitForChild("Humanoid", 8) end)
			end
			environment.task.wait(0.4)
			refreshCharacter()
			if enabled and context.configuration.invis.on and player.Character then start() end
		end)
	end)
	context.section:ToggleKey({Text = "Invisible", Default = false,
		Bind = globals.__pulseBindFromName(context.configuration.invis.key), Callback = function(enabled)
			context.configuration.invis.on = not not enabled
			if enabled then start() else stop() end
		end, OnBind = function(key) context.configuration.invis.key = key and key.Name or "" end})
	globals.__pulseSetInvis = function(enabled)
		enabled = not not enabled
		if enabled == not not context.configuration.invis.on then return end
		context.configuration.invis.on = enabled
		if enabled then start() else stop() end
	end
	globals.__pulseGetInvis = function() return not not context.configuration.invis.on end
	return stop
end

function Movement.installSpinAndBhop(context)
	local environment = context.environment
	local globals, settings = environment.getgenv(), context.configuration
	local modes = {"Smooth", "Jitter", "Backwards", "Helicopter", "Break Dance", "Top Rock", "Air Dance",
		"Hero Flip", "Twirl", "Jacks", "Floss", "Tantrum", "Robot"}
	local animations = {
		Helicopter = {yaw = 2.4, emote = {10714347453, 1}}, ["Break Dance"] = {yaw = 1.8, emote = {10714003221, 1.3}},
		["Top Rock"] = {yaw = 1, emote = {10714336041, 1.4}}, ["Air Dance"] = {yaw = 1.4, emote = {10713957138, 1.5}},
		["Hero Flip"] = {yaw = 1.2, emote = {10714360164, 1.2}}, Twirl = {yaw = 2.2, emote = {10714293450, 1.5}},
		Jacks = {yaw = 1.6, emote = {10714375667, 1.6}}, Floss = {yaw = 1.2, emote = {10714340543, 1.4}},
		Tantrum = {yaw = 1.5, emote = {10714340558, 1.5}}, Robot = {yaw = 0.8, emote = {10714392151, 1.3}},
	}
	local animationState = {tracks = {}}
	globals.__pulseSpinAnim = {anim = animations, sa = animationState}
	local spinning, jitterTimer, jitter = false, 0, false
	local speed, landedAt, wasGrounded, reserve, chainUntil = 0, 0, true, 0, 0
	local sounds

	local function stopAnimation()
		local track = animationState.track
		animationState.track = nil
		if track then pcall(function() track:Stop(0.25) end) end
	end
	local function animate(character, humanoid, animation, spinSpeed)
		if animationState.char ~= character then
			stopAnimation()
			animationState.char, animationState.tracks = character, {}
		end
		local track = animationState.tracks[animation[1]]
		if not track then
			local ok, result = pcall(function()
				local animator = humanoid:FindFirstChildOfClass("Animator") or humanoid
				local asset = environment.Instance.new("Animation")
				asset.AnimationId = "rbxassetid://" .. animation[1]
				local loaded = animator:LoadAnimation(asset)
				loaded.Priority, loaded.Looped = environment.Enum.AnimationPriority.Action4, true
				return loaded
			end)
			if not ok or not result then return end
			track = result
			animationState.tracks[animation[1]] = track
		end
		if animationState.track ~= track then
			stopAnimation()
			animationState.track = track
			pcall(function() track:Play(0.25) end)
		end
		local playback = math.clamp(animation[2] * (0.8 + spinSpeed / 50), 0.5, 4)
		pcall(function() if math.abs(track.Speed - playback) > 0.01 then track:AdjustSpeed(playback) end end)
	end
	local function jumpSound()
		if not settings.bhopSound then return end
		if not sounds then
			sounds = {}
			for _, id in ipairs({7338942417, 7338942345, 7338942259, 7338942180}) do
				local ok, sound = pcall(function()
					local object = environment.Instance.new("Sound")
					object.SoundId, object.Volume, object.Parent = "rbxassetid://" .. id, 2, context.workspace
					return object
				end)
				if ok and sound then table.insert(sounds, sound) end
			end
		end
		if #sounds > 0 then
			local sound = sounds[math.random(1, #sounds)]
			pcall(function() sound:Play() end)
		end
	end
	local function yaw(frame)
		local look = frame.LookVector
		return math.atan2(-look.X, -look.Z)
	end
	local function spinAngle(root, delta)
		local mode = settings.spin.mode or "Smooth"
		local spinSpeed = math.clamp(tonumber(settings.spin.speed) or 10, 1, 100)
		local current, animation = yaw(root.CFrame), animations[mode]
		if animation then return current + spinSpeed * animation.yaw * delta end
		local camera = context.workspace.CurrentCamera
		local cameraYaw = camera and yaw(camera.CFrame) or 0
		if mode == "Jitter" then
			jitterTimer += delta
			if jitterTimer >= 1 / math.max(spinSpeed * 0.6, 0.5) then jitterTimer, jitter = 0, not jitter end
			return cameraYaw + (jitter and math.rad(75) or -math.rad(75))
		end
		if mode == "Backwards" then return cameraYaw + math.pi end
		return current + spinSpeed * delta
	end
	context.connect(context.runService.Stepped, function()
		local animation = settings.spin and settings.spin.on and animations[settings.spin.mode or ""]
		if not animation then
			stopAnimation()
			return
		end
		local character = context.player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not humanoid or humanoid.Health <= 0 or character:FindFirstChild("Gun") then
			stopAnimation()
			return
		end
		animate(character, humanoid, animation.emote, math.clamp(tonumber(settings.spin.speed) or 10, 1, 100))
	end)
	context.connect(context.runService.Heartbeat, function(delta)
		if not (settings.spin and settings.spin.on) and not settings.bhop and not spinning then
			if globals.__pulseBhopChain then
				speed, reserve, chainUntil = 0, 0, 0
				globals.__pulseBhopSpeed, globals.__pulseBhopChain = 0, false
			end
			return
		end
		local character = context.player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if settings.spin and settings.spin.on then
			if humanoid and root and humanoid.Health > 0 then
				spinning = true
				pcall(function()
					humanoid.AutoRotate = false
					if environment.os.clock() < (tonumber(globals.__pulseShotHold) or 0) then return end
					root.CFrame = environment.CFrame.new(root.Position) * environment.CFrame.Angles(0, spinAngle(root, delta), 0)
				end)
			end
		end
		if not (settings.spin and settings.spin.on) and spinning then
			spinning = false
			if humanoid and root then
				pcall(function()
					humanoid.AutoRotate = true
					root.AssemblyAngularVelocity = environment.Vector3.new(0, 0, 0)
				end)
			end
		end

		local status
		pcall(function() status = humanoid:GetState() end)
		local stateTypes = environment.Enum.HumanoidStateType
		if settings.bhop and humanoid and root and humanoid.Health > 0 and not globals.__pulseTouchFlinging and status ~= stateTypes.Climbing then
			local invisible = globals.__pulseInvis
			local grounded = invisible and invisible.active and invisible.grounded
				or (not (invisible and invisible.active) and humanoid.FloorMaterial ~= environment.Enum.Material.Air
					and status ~= stateTypes.Freefall and status ~= stateTypes.Jumping)
			local now, velocity = environment.os.clock(), root.AssemblyLinearVelocity
			local power, walkSpeed = settings.bhopPower or 5, humanoid.WalkSpeed
			if grounded and not wasGrounded then
				landedAt = now
			end
			if not grounded and wasGrounded and velocity.Y > 2 and humanoid.MoveDirection.Magnitude > 0.1 then
				speed = speed > 0 and now - landedAt <= 0.25 and speed + 2 + power * 1.2 or math.max(speed, walkSpeed + 2 + power)
				jumpSound()
			end
			if grounded and now - landedAt > 0.3 then speed = 0 end
			local movement = humanoid.MoveDirection
			if speed > 0 and movement.Magnitude > 0.1 then
				speed = math.min(speed, math.max(walkSpeed * (2 + 0.4 * power), 100))
				if not grounded or now - landedAt <= 0.25 then
					local direction = environment.Vector3.new(movement.X, 0, movement.Z).Unit
					local desired = math.max(speed, tonumber(globals.__pulseGlitchCur) or 0)
					root.AssemblyLinearVelocity = environment.Vector3.new(direction.X * desired, velocity.Y, direction.Z * desired)
				end
			end
			wasGrounded = grounded
			if speed > 0 then
				reserve, chainUntil = math.max(reserve, speed + 2 + power * 1.2), now + 0.5
			end
			if not (speed > 0) and now > chainUntil then
				reserve = 0
			end
			globals.__pulseBhopSpeed = math.max(speed, reserve, walkSpeed + 2 + power)
			globals.__pulseBhopChain = speed > 0 or now <= chainUntil
		else
			wasGrounded, speed = true, 0
			if reserve > 0 and environment.os.clock() <= chainUntil then
				globals.__pulseBhopSpeed, globals.__pulseBhopChain = reserve, true
			else
				reserve, chainUntil = 0, 0
				globals.__pulseBhopSpeed, globals.__pulseBhopChain = 0, false
			end
		end
	end)
	if not table.find(modes, settings.spin.mode) then settings.spin.mode = "Smooth" end
	if not table.find(modes, context.defaults.spin.mode) then context.defaults.spin.mode = "Smooth" end
	context.section:ToggleKey({Text = "Spin", Default = context.defaults.spin.on,
		Bind = globals.__pulseBindFromName(settings.spin.key), Callback = function(enabled) settings.spin.on = not not enabled end,
		OnBind = function(key) settings.spin.key = key and key.Name or "" end, Settings = function()
			local options = {}
			for _, mode in ipairs(modes) do table.insert(options, {code = mode, label = mode == "Smooth" and "Classic" or mode}) end
			context.section:Dropdown({Text = "Spin Mode", Options = options, Default = context.defaults.spin.mode, Callback = function(value)
				settings.spin.mode, jitterTimer, jitter = value, 0, false
			end})
			context.section:Slider({Text = "Spin Speed", Min = 1, Max = 100, Default = context.defaults.spin.speed or 10, Decimals = 0,
				Callback = function(value) settings.spin.speed = value end})
		end})
	context.section:ToggleKey({Text = "Bhop", Default = context.defaults.bhop,
		Bind = globals.__pulseBindFromName(settings.bhopKey), Callback = function(enabled) settings.bhop = not not enabled end,
		OnBind = function(key) settings.bhopKey = key and key.Name or "" end, Settings = function()
			context.section:Slider({Text = "Bhop Power", Min = 1, Max = 10, Default = context.defaults.bhopPower or 5, Decimals = 0,
				Callback = function(value) settings.bhopPower = value end})
			context.section:Toggle({Text = "Bhop Sound", Default = context.defaults.bhopSound,
				Callback = function(value) settings.bhopSound = not not value end})
		end})

	return function()
		stopAnimation()
		local character = context.player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if spinning and humanoid and root then
			pcall(function()
				humanoid.AutoRotate = true
				root.AssemblyAngularVelocity = environment.Vector3.new(0, 0, 0)
			end)
		end
		globals.__pulseBhopSpeed, globals.__pulseBhopChain = 0, false
	end
end

function Movement.installFly(context)
	local environment = context.environment
	local enum, vector, cframe = environment.Enum, environment.Vector3, environment.CFrame
	local states = enum.HumanoidStateType
	local zero, up = vector.new(0, 0, 0), vector.new(0, 1, 0)
	local settings, globals = context.configuration.fly, environment.getgenv()
	local state = {velocity = zero, bank = 0, lastUp = 0}
	local upHeld, downHeld, lastJump = false, false, 0
	local methods = {}

	local function destroy(name)
		local object = state[name]
		if object then pcall(function() object:Destroy() end) end
		state[name] = nil
	end
	local function motors(root)
		if not state.velocityMotor or state.velocityMotor.Parent ~= root then
			destroy("velocityMotor")
			local motor = environment.Instance.new("BodyVelocity")
			motor.MaxForce = vector.new(9e9, 9e9, 9e9)
			motor.Velocity = vector.new(0, 0.1, 0)
			motor:SetAttribute("PulseMine", true)
			motor.Parent = root
			state.velocityMotor = motor
		end
		if not state.gyro or state.gyro.Parent ~= root then
			destroy("gyro")
			local gyro = environment.Instance.new("BodyGyro")
			gyro.P = 90000
			gyro.MaxTorque = vector.new(9e9, 9e9, 9e9)
			gyro.CFrame = root.CFrame
			gyro:SetAttribute("PulseMine", true)
			gyro.Parent = root
			state.gyro, state.gyroFrame = gyro, root.CFrame
		end
	end
	local function changeState(humanoid, target)
		local ok, current = pcall(function() return humanoid:GetState() end)
		if ok and current ~= target then pcall(function() humanoid:ChangeState(target) end) end
	end
	local function setStates(humanoid, disabled, enabled)
		state.savedStates = state.savedStates or {}
		local function remember(value)
			if state.savedStates[value] ~= nil then return end
			local ok, current = pcall(function() return humanoid:GetStateEnabled(value) end)
			state.savedStates[value] = not (ok and current == false)
		end
		for _, value in ipairs(disabled) do
			remember(value)
			pcall(function() humanoid:SetStateEnabled(value, false) end)
		end
		if enabled then
			remember(enabled)
			pcall(function() humanoid:SetStateEnabled(enabled, true) end)
		end
	end
	local function cleanup()
		local humanoid = state.humanoid
		local character = humanoid and humanoid.Parent
		local savedStates = state.savedStates
		state.savedStates = nil
		if humanoid and savedStates then
			for value, enabled in pairs(savedStates) do pcall(function() humanoid:SetStateEnabled(value, enabled) end) end
			if humanoid.Parent and humanoid.Health > 0 then pcall(function() humanoid:ChangeState(states.Freefall) end) end
		end
		destroy("velocityMotor")
		destroy("gyro")
		destroy("platform")
		if state.stand and humanoid then pcall(function() humanoid.PlatformStand = false end) end
		if state.animationDisabled and character then
			local animate = character:FindFirstChild("Animate")
			if animate then pcall(function() animate.Disabled = false end) end
		end
		state.stand, state.animationDisabled = false, false
		state.method, state.humanoid, state.root, state.gyroFrame = nil, nil, nil, nil
		state.level, state.position, state.yaw, state.face = nil, nil, nil, nil
		state.velocity, state.bank, state.lastUp = zero, 0, 0
	end
	local function stand(character, humanoid)
		if not humanoid.PlatformStand then pcall(function() humanoid.PlatformStand = true end) end
		state.stand = true
		local animate = character:FindFirstChild("Animate")
		if animate and not animate.Disabled then
			pcall(function() animate.Disabled = true end)
			state.animationDisabled = true
		end
		local animator = humanoid:FindFirstChildOfClass("Animator")
		if animator then
			for _, track in ipairs(animator:GetPlayingAnimationTracks()) do pcall(function() track:Stop(0) end) end
		end
	end
	local function facing(root, movement, velocity, fallback, delta)
		local horizontal = vector.new(movement.X, 0, movement.Z)
		local drift = vector.new(velocity.X, 0, velocity.Z)
		local direction = horizontal.Magnitude > 0.01 and horizontal.Unit or (drift.Magnitude > 0.5 and drift.Unit or fallback)
		local target = cframe.lookAt(root.Position, root.Position + direction)
		state.gyroFrame = state.gyroFrame and state.gyroFrame:Lerp(target, math.min(1, 8 * delta)) or target
		state.gyro.CFrame = state.gyroFrame
	end
	local function height(humanoid, root)
		if humanoid.RigType == enum.HumanoidRigType.R6 then return root.Size.Y / 2 + 2 end
		return humanoid.HipHeight + root.Size.Y / 2
	end
	local function direction(humanoid)
		local camera, move = context.workspace.CurrentCamera, humanoid.MoveDirection
		local forward, result = vector.new(0, 0, -1), zero
		if camera then
			local cameraFrame = camera.CFrame
			local look = cameraFrame.LookVector
			local flat = vector.new(look.X, 0, look.Z)
			forward = flat.Magnitude > 0.01 and flat.Unit or forward
			if move.Magnitude > 0 then
				local right = cameraFrame.RightVector
				local flatRight = vector.new(right.X, 0, right.Z)
				flatRight = flatRight.Magnitude > 0.01 and flatRight.Unit or vector.new(1, 0, 0)
				result = look * move:Dot(forward) + flatRight * move:Dot(flatRight)
			end
		end
		local vertical = (upHeld or environment.os.clock() - lastJump < 0.15) and 1 or 0
		if downHeld then vertical -= 1 end
		return result, vertical, forward
	end

	methods.Classic = {
		start = function(humanoid, root)
			motors(root)
			setStates(humanoid, {states.Freefall})
			pcall(function() humanoid:ChangeState(states.Running) end)
		end,
		step = function(humanoid, root, character, delta, movement, vertical, forward, speed)
			motors(root)
			stand(character, humanoid)
			local target = movement + up * vertical
			local velocity = target.Magnitude > 0.01 and target.Unit * speed or zero
			state.velocityMotor.Velocity = velocity
			facing(root, movement, velocity, forward, delta)
		end,
	}
	methods.CFrame = {
		start = function(humanoid, root)
			setStates(humanoid, {states.Freefall, states.FallingDown, states.Ragdoll, states.Jumping})
			state.position = root.Position
		end,
		step = function(humanoid, root, _, delta, movement, vertical, forward, speed)
			changeState(humanoid, states.Running)
			local position = root.Position
			if not state.position or (position - state.position).Magnitude > 8 then state.position = position end
			local target = movement + up * vertical
			if target.Magnitude > 0.01 then state.position += target.Unit * speed * delta end
			local look = root.CFrame.LookVector
			local facingNow = vector.new(look.X, 0, look.Z)
			facingNow = facingNow.Magnitude > 0.01 and facingNow.Unit or forward
			local desired = vector.new(movement.X, 0, movement.Z)
			desired = desired.Magnitude > 0.01 and desired.Unit or facingNow
			local smoothed = facingNow:Lerp(desired, math.min(1, 10 * delta))
			if smoothed.Magnitude < 0.01 then smoothed = desired end
			root.CFrame = cframe.lookAt(state.position, state.position + smoothed.Unit)
			root.AssemblyLinearVelocity, root.AssemblyAngularVelocity = zero, zero
		end,
	}
	methods.Swim = {
		start = function(humanoid, root)
			motors(root)
			setStates(humanoid, {states.Freefall, states.Running, states.RunningNoPhysics, states.Landed, states.Jumping,
				states.Climbing, states.FallingDown, states.GettingUp, states.Ragdoll}, states.Swimming)
			changeState(humanoid, states.Swimming)
		end,
		step = function(humanoid, root, _, delta, movement, vertical, forward, speed)
			motors(root)
			changeState(humanoid, states.Swimming)
			local target = movement + up * vertical
			local velocity = target.Magnitude > 0.01 and target.Unit * speed or zero
			state.velocity = state.velocity:Lerp(velocity, math.min(1, 9 * delta))
			state.velocityMotor.Velocity = state.velocity
			facing(root, movement, state.velocity, forward, delta)
		end,
	}
	methods["Air Walk"] = {
		start = function(humanoid, root)
			setStates(humanoid, {states.Jumping, states.Freefall, states.FallingDown, states.Ragdoll})
			state.level = root.Position.Y - height(humanoid, root)
		end,
		step = function(humanoid, root, _, delta, _, vertical, _, speed)
			if not state.platform or not state.platform.Parent then
				local platform = environment.Instance.new("Part")
				platform.Name, platform.Size = "PulseAirWalk", vector.new(10, 1, 10)
				platform.Anchored, platform.CanTouch, platform.CastShadow, platform.Transparency = true, false, false, 1
				platform:SetAttribute("PulseMine", true)
				platform.CFrame = cframe.new(root.Position.X, state.level - 0.5, root.Position.Z)
				platform.Parent = context.workspace
				state.platform = platform
			end
			changeState(humanoid, states.Running)
			local ascent, position = math.clamp(speed, 10, 120), root.Position
			local feet = position.Y - height(humanoid, root)
			if vertical ~= 0 then
				state.level += vertical * ascent * delta
				local velocity = root.AssemblyLinearVelocity
				root.AssemblyLinearVelocity = vector.new(velocity.X, vertical * ascent, velocity.Z)
			else
				if state.lastUp ~= 0 then
					local velocity = root.AssemblyLinearVelocity
					root.AssemblyLinearVelocity = vector.new(velocity.X, 0, velocity.Z)
				end
				if humanoid.FloorMaterial ~= enum.Material.Air and feet > state.level + 0.2 then state.level = feet end
			end
			state.lastUp = vertical
			state.platform.CFrame = cframe.new(position.X, state.level - 0.5, position.Z)
		end,
	}
	methods.Glide = {
		start = function(humanoid, root)
			motors(root)
			setStates(humanoid, {states.Freefall})
			pcall(function() humanoid:ChangeState(states.Running) end)
		end,
		step = function(humanoid, root, character, delta, movement, vertical, forward, speed)
			motors(root)
			stand(character, humanoid)
			local target = movement + up * vertical
			local velocity = target.Magnitude > 0.01 and target.Unit * speed or zero
			local rate = velocity.Magnitude > 0.01 and 2.2 or 1.6
			state.velocity = state.velocity:Lerp(velocity, 1 - math.exp(-rate * delta))
			if velocity.Magnitude < 0.01 and state.velocity.Magnitude < 0.3 then state.velocity = zero end
			state.velocityMotor.Velocity = state.velocity
			local horizontal = vector.new(state.velocity.X, 0, state.velocity.Z)
			local horizontalSpeed = horizontal.Magnitude
			if horizontalSpeed > 1 then state.face = horizontal.Unit end
			local face = state.face or forward
			local ratio = math.clamp(state.velocity.Magnitude / math.max(speed, 1), 0, 1)
			local pitch = math.atan2(state.velocity.Y, math.max(horizontalSpeed, 0.001))
			local angle = math.clamp(ratio * (math.rad(65) - pitch * 0.6), 0, math.rad(115))
			local yaw = math.atan2(-face.X, -face.Z)
			local turn = state.yaw and ((yaw - state.yaw + math.pi) % (2 * math.pi) - math.pi) / math.max(delta, 1 / 240) or 0
			state.yaw = yaw
			local bank = math.clamp(turn * 0.3, -0.75, 0.75) * ratio
			state.bank += (bank - state.bank) * (1 - math.exp(-6 * delta))
			local targetFrame = cframe.lookAt(root.Position, root.Position + face)
				* cframe.Angles(0, 0, state.bank) * cframe.Angles(-angle, 0, 0)
			state.gyroFrame = state.gyroFrame and state.gyroFrame:Lerp(targetFrame, math.min(1, 8 * delta)) or targetFrame
			state.gyro.CFrame = state.gyroFrame
		end,
	}
	context.connect(context.inputService.JumpRequest, function() lastJump = environment.os.clock() end)
	context.connect(context.inputService.InputBegan, function(input, processed)
		if processed or input.UserInputType ~= enum.UserInputType.Keyboard then return end
		if input.KeyCode == enum.KeyCode.Space then upHeld = true end
		if input.KeyCode == enum.KeyCode.LeftControl then downHeld = true end
	end)
	context.connect(context.inputService.InputEnded, function(input)
		if input.KeyCode == enum.KeyCode.Space then upHeld = false end
		if input.KeyCode == enum.KeyCode.LeftControl then downHeld = false end
	end)
	context.connect(context.runService.Stepped, function(_, delta)
		if not context.configuration.fly or not settings.on then
			globals.__pulseFlyActive = false
			if state.method then cleanup() end
			return
		end

		local speed = tonumber(settings.speed) or 60
		globals.__pulseFlyActive, globals.__pulseFlySpeed = true, speed
		local character = context.player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not humanoid or not root or humanoid.Health <= 0 then
			if state.method then cleanup() end
			return
		end
		local method = methods[settings.method] and settings.method or "Classic"
		if state.method ~= method or state.humanoid ~= humanoid or state.root ~= root then
			if state.method then cleanup() end
			state.method, state.humanoid, state.root = method, humanoid, root
			methods[method].start(humanoid, root)
		end
		delta = math.clamp(tonumber(delta) or 1 / 60, 0, 0.1)
		local movement, vertical, forward = direction(humanoid)
		methods[method].step(humanoid, root, character, delta, movement, vertical, forward, speed)
	end)
	context.section:ToggleKey({Text = "Fly", Default = context.defaults.fly.on,
		Bind = globals.__pulseBindFromName(settings.key), Callback = function(enabled) settings.on = not not enabled end,
		OnBind = function(key) settings.key = key and key.Name or "" end, Settings = function()
			context.section:Slider({Text = "Fly Speed", Min = 10, Max = 300, Default = context.defaults.fly.speed or 60,
				Decimals = 0, Callback = function(value) settings.speed = value end})
			local options = {}
			for _, method in ipairs({"Classic", "CFrame", "Swim", "Air Walk", "Glide"}) do
				table.insert(options, {code = method, label = method})
			end
			context.section:Dropdown({Text = "Fly Method", Options = options, Default = context.defaults.fly.method or "Classic",
				Callback = function(value) if methods[value] then settings.method = value end end})
		end})

	return function()
		globals.__pulseFlyActive = false
		cleanup()
	end
end

function Movement.installSpeed(context)
	local environment = context.environment
	local section = context.section
	local state = {on = false, value = 16, method = "WalkSpeed", base = 16, applied = false, elapsed = 0}
	local methods = {"WalkSpeed", "CFrame", "TP Walk", "Velocity", "Mover"}
	local jumpEnabled, jumpPower = false, 50

	local function humanoid()
		local character = context.player.Character
		return character and character:FindFirstChildOfClass("Humanoid")
	end
	local function dropMover()
		if not state.mover then return end
		pcall(function() state.mover:Destroy() end)
		state.mover = nil
	end
	local function apply()
		local characterHumanoid = humanoid()
		if not characterHumanoid then return end

		if state.on and state.method == "WalkSpeed" then
			if characterHumanoid.WalkSpeed ~= state.value then characterHumanoid.WalkSpeed = state.value end
			state.applied = true
			return
		end
		if state.applied then
			state.applied = false
			if characterHumanoid.WalkSpeed ~= state.base then characterHumanoid.WalkSpeed = state.base end
		end
	end
	local function step(_, delta)
		if not state.on or state.method == "WalkSpeed" or context.configuration.fly and context.configuration.fly.on then
			dropMover()
			return
		end

		local characterHumanoid = humanoid()
		local character = context.player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not characterHumanoid or not root or characterHumanoid.Health <= 0 or characterHumanoid.Sit then
			dropMover()
			return
		end

		delta = math.clamp(tonumber(delta) or 1 / 60, 0, 0.1)
		local direction = characterHumanoid.MoveDirection
		local movement = environment.Vector3.new(direction.X, 0, direction.Z)
		if movement.Magnitude > 1 then movement = movement.Unit end
		local moving = movement.Magnitude > 0.01
		local extra = state.value - characterHumanoid.WalkSpeed

		if state.method == "CFrame" then
			dropMover()
			if moving and extra > 0 then root.CFrame = root.CFrame + movement * extra * delta end
			return
		end
		if state.method == "TP Walk" then
			dropMover()
			state.elapsed += delta
			if state.elapsed >= 0.1 then
				local interval = math.min(state.elapsed, 0.2)
				state.elapsed = 0
				if moving and extra > 0 then root.CFrame = root.CFrame + movement * extra * interval end
			end
			return
		end
		if state.method == "Velocity" then
			dropMover()
			if moving then
				root.AssemblyLinearVelocity = environment.Vector3.new(movement.X * state.value,
					root.AssemblyLinearVelocity.Y, movement.Z * state.value)
			end
			return
		end
		if state.method == "Mover" then
			if not state.mover or state.mover.Parent ~= root then
				dropMover()
				local mover = environment.Instance.new("BodyVelocity")
				mover.Name = "PulseSpeedMover"
				mover.MaxForce = environment.Vector3.new(100000, 0, 100000)
				mover.P = 10000
				mover:SetAttribute("PulseMine", true)
				mover.Velocity = environment.Vector3.zero
				mover.Parent = root
				state.mover = mover
			end
			state.mover.Velocity = movement * state.value
		end
	end
	local function applyJump()
		local characterHumanoid = humanoid()
		if characterHumanoid and jumpEnabled then
			characterHumanoid.UseJumpPower = true
			characterHumanoid.JumpPower = jumpPower
		end
	end

	context.connect(context.runService.Stepped, step)
	local speed
	local globals = environment.getgenv()
	globals.__pulseSetSpeed = function(enabled)
		enabled = not not enabled
		if speed and speed.Set then
			pcall(speed.Set, enabled)
			return
		end

		state.on = enabled
		if not enabled then dropMover() end
		apply()
	end
	globals.__pulseGetSpeed = function() return not not state.on end
	speed = section:ToggleKey({Text = "Walk Speed", Default = false, Callback = function(enabled)
		state.on = not not enabled
		if not state.on then dropMover() end
		apply()
	end, Settings = function()
		section:Slider({Text = "Walk Speed Value", Min = 16, Max = 100, Default = 16, Decimals = 0,
			Callback = function(value)
				state.value = tonumber(value) or 16
				apply()
			end})
		local options = {}
		for _, method in ipairs(methods) do table.insert(options, {code = method, label = method}) end
		section:Dropdown({Text = "Speed Method", Options = options, Default = "WalkSpeed", Callback = function(value)
			if not table.find(methods, value) then return end
			state.method, state.elapsed = value, 0
			dropMover()
			apply()
		end})
	end})
	section:Toggle({Text = "Jump Power", Default = false, Callback = function(enabled)
		jumpEnabled = enabled
		if enabled then
			applyJump()
			return
		end

		local characterHumanoid = humanoid()
		if characterHumanoid then
			characterHumanoid.UseJumpPower = true
			characterHumanoid.JumpPower = 50
		end
	end, Settings = function()
		section:Slider({Text = "Jump Power Value", Min = 50, Max = 200, Default = 50, Decimals = 0,
			Callback = function(value)
				jumpPower = value
				applyJump()
			end})
	end})
	if context.isAlive then
		environment.task.spawn(function()
			while context.isAlive() do
				environment.task.wait(0.5)
				local characterHumanoid = humanoid()
				if characterHumanoid then
					apply()
					if jumpEnabled then
						if not characterHumanoid.UseJumpPower then characterHumanoid.UseJumpPower = true end
						if characterHumanoid.JumpPower ~= jumpPower then characterHumanoid.JumpPower = jumpPower end
					end
				end
			end
		end)
	end

	return function()
		state.on = false
		dropMover()
		apply()
	end
end

function Movement.installGlitch(context)
	local environment = context.environment
	local globals = environment.getgenv()
	local state = {on = false, max = 120, acceleration = 60, speed = 0, landedAt = 0, airborne = false}
	local humanoidStates = environment.Enum.HumanoidStateType

	local function publish(speed)
		globals.__pulseGlitchCur = speed
		globals.__pulseGlitchSpeed = speed > 0 and speed + 6 or 0
	end
	local function reset()
		if state.speed == 0 and not state.airborne then return end
		state.speed, state.airborne = 0, false
		publish(0)
	end
	local function step(delta)
		if not state.on then
			reset()
			return
		end

		local character = context.player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = humanoid and humanoid.RootPart
		if not root or humanoid.Health <= 0 or globals.__pulseFlyActive or globals.__pulseTouchFlinging then
			reset()
			return
		end

		local status = humanoid:GetState()
		if status == humanoidStates.Climbing or status == humanoidStates.Swimming
			or status == humanoidStates.Seated or status == humanoidStates.Dead then
			reset()
			return
		end

		delta = math.min(delta or 1 / 60, 0.1)
		local now = environment.os.clock()
		local inAir = status == humanoidStates.Freefall or status == humanoidStates.Jumping
		local direction = humanoid.MoveDirection
		local movement = environment.Vector3.new(direction.X, 0, direction.Z)
		local moving = movement.Magnitude > 0.1
		local velocity = root.AssemblyLinearVelocity
		local horizontal = environment.Vector3.new(velocity.X, 0, velocity.Z)
		local current = horizontal.Magnitude

		if inAir then
			state.airborne = true
			if moving then
				state.speed = math.max(state.speed, humanoid.WalkSpeed)
				if current > state.speed and current <= state.max then state.speed = current end
				if state.speed < state.max then state.speed = math.min(state.max, state.speed + state.acceleration * delta) end
			end
		else
			if state.airborne then state.airborne, state.landedAt = false, now end
			if now - state.landedAt > 0.3 then state.speed = 0 end
		end

		state.speed = math.min(state.speed, state.max)
		publish(state.speed)
		if state.speed > 0 and moving and (inAir or now - state.landedAt <= 0.25) and current < state.speed + 1 then
			local desired = movement.Unit * state.speed
			if (horizontal - desired).Magnitude > 0.5 then
				root.AssemblyLinearVelocity = environment.Vector3.new(desired.X, velocity.Y, desired.Z)
			end
		end
	end

	context.connect(context.runService.Heartbeat, step)
	local toggle = context.section:ToggleKey({Text = "Speed Glitch", Default = false, Callback = function(enabled)
		state.on, state.speed, state.airborne = not not enabled, 0, false
		publish(0)
	end, Settings = function()
		context.section:Slider({Text = "Glitch Speed", Min = 30, Max = 300, Default = 120, Decimals = 0,
			Callback = function(value) state.max = tonumber(value) or 120 end})
		context.section:Slider({Text = "Glitch Acceleration", Min = 10, Max = 300, Default = 60, Decimals = 0,
			Callback = function(value) state.acceleration = tonumber(value) or 60 end})
	end})
	globals.__pulseSetSGlitch = function(enabled)
		enabled = not not enabled
		if toggle and toggle.Set then
			pcall(toggle.Set, enabled)
			return
		end
		state.on = enabled
	end
	globals.__pulseGetSGlitch = function() return not not state.on end

	return function()
		state.on = false
		publish(0)
	end
end

function Movement.installWallHop(context)
	local environment = context.environment
	local vector, cframe, enum = environment.Vector3, environment.CFrame, environment.Enum
	local workspace, globals = context.workspace, environment.getgenv()
	local state = {on = false, mode = "Press", angle = 90, camFlick = false, last = 0, press = 0,
		edgeAt = -1, edgeAir = false, used = -2, held = false, filterT = 0}
	globals.__pulseWallHop = state
	local rays = environment.RaycastParams.new()
	rays.FilterType = enum.RaycastFilterType.Exclude
	pcall(function() rays.RespectCanCollide = true end)
	local overlaps = environment.OverlapParams.new()
	overlaps.FilterType = enum.RaycastFilterType.Exclude
	pcall(function() overlaps.RespectCanCollide = true end)
	pcall(function() overlaps.MaxParts = 1 end)
	local directions = {}
	for index = 0, 7 do
		local angle = index * math.pi / 4
		table.insert(directions, vector.new(math.sin(angle), 0, -math.cos(angle)))
	end
	local function filter(character)
		local now = environment.os.clock()
		if state.fchar == character and now - state.filterT < 1 then return end
		state.fchar, state.filterT = character, now
		local ignored = {character}
		for _, player in ipairs(context.players:GetPlayers()) do
			if player.Character and player.Character ~= character then table.insert(ignored, player.Character) end
		end
		local platform = workspace:FindFirstChild("PulseAirWalk")
		if platform then table.insert(ignored, platform) end
		rays.FilterDescendantsInstances, overlaps.FilterDescendantsInstances = ignored, ignored
	end
	local function jumpPower(humanoid)
		if humanoid.UseJumpPower then return math.max(humanoid.JumpPower, 20) end
		return math.sqrt(2 * workspace.Gravity * math.max(humanoid.JumpHeight, 2))
	end
	local function findWall(character, humanoid, root)
		filter(character)
		local look = root.CFrame.LookVector
		local horizontal = vector.new(look.X, 0, look.Z)
		local rotation = cframe.Angles(0, horizontal.Magnitude > 0.01 and math.atan2(-horizontal.X, -horizontal.Z) or 0, 0)
		local distance = root.Size.X / 2 + 0.85
		local height = humanoid.RigType == enum.HumanoidRigType.R6 and root.Size.Y / 2 + 2 or humanoid.HipHeight + root.Size.Y / 2
		local position, now = root.Position, environment.os.clock()
		if not state.terrAt or now - state.terrAt > 15 then
			state.terrAt = now
			local ok, cells = pcall(function() return workspace.Terrain:CountCells() end)
			state.noTerrain = ok and cells == 0
		end
		if state.noTerrain then
			local vertical = math.max(height * 0.6, root.Size.Y * 0.5)
			local ok, nearby = pcall(function()
				return workspace:GetPartBoundsInRadius(position, math.sqrt(distance * distance + vertical * vertical) + 0.25, overlaps)
			end)
			if ok and type(nearby) == "table" and #nearby == 0 then return nil end
		end
		local nearest, nearestDirection, nearestDistance
		local function cast(direction)
			for _, y in ipairs({-height * 0.6, 0, root.Size.Y * 0.5}) do
				local hit = workspace:Raycast(position + vector.new(0, y, 0), direction * distance, rays)
				if hit and math.abs(hit.Normal.Y) < 0.4 and (not nearestDistance or hit.Distance < nearestDistance) then
					nearest, nearestDirection, nearestDistance = hit, direction, hit.Distance
				end
			end
		end
		local movement = humanoid.MoveDirection
		movement = vector.new(movement.X, 0, movement.Z)
		if movement.Magnitude > 0.1 then cast(movement.Unit) end
		for _, direction in ipairs(directions) do cast(rotation:VectorToWorldSpace(direction)) end
		return nearest, nearestDirection
	end
	local function rotateCamera(angle, position)
		local camera = workspace.CurrentCamera
		if camera then
			pcall(function() camera.CFrame = cframe.new(position) * cframe.Angles(0, angle, 0) * cframe.new(-position) * camera.CFrame end)
		end
	end
	context.connect(context.inputService.JumpRequest, function() state.press = environment.os.clock() end)
	context.connect(context.runService.Stepped, function()
		local character = context.player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not humanoid or not root or humanoid.Health <= 0 then return end
		local now, back = environment.os.clock(), state.back
		if back and now >= back.t then
			state.back = nil
			if back.hrp == root and root.Parent then pcall(function() root.CFrame = cframe.new(root.Position) * back.rot end) end
			if back.cam then rotateCamera(-back.cam, root.Position) end
			if back.ar then pcall(function() if back.ar.AutoRotate == false then back.ar.AutoRotate = true end end) end
		end
		local airborne = humanoid.FloorMaterial == enum.Material.Air
		local pressed = humanoid.Jump or context.inputService:IsKeyDown(enum.KeyCode.Space) or now - state.press < 0.12
		if pressed and not state.held then state.edgeAt, state.edgeAir = now, airborne end
		state.held = pressed
		if not state.on or state.back or globals.__pulseFlyActive or not airborne or now - state.last < 0.25 then return end
		local current = humanoid:GetState()
		if current ~= enum.HumanoidStateType.Freefall and current ~= enum.HumanoidStateType.Jumping then return end
		local vertical, power = root.AssemblyLinearVelocity.Y, jumpPower(humanoid)
		if state.mode == "Hold" and (not pressed or vertical > power * 0.1) then return end
		if state.mode ~= "Hold" and (not state.edgeAir or state.used == state.edgeAt or now - state.edgeAt > 0.15 or vertical > power * 0.7) then return end
		local hit, direction = findWall(character, humanoid, root)
		if not hit then return end
		state.last, state.used = now, state.edgeAt
		local normal = vector.new(hit.Normal.X, 0, hit.Normal.Z)
		normal = normal.Magnitude > 0.01 and normal.Unit or -direction
		local look = root.CFrame.LookVector
		look = vector.new(look.X, 0, look.Z)
		local sign = look.Magnitude > 0.01 and look:Cross(-normal).Y < 0 and -1 or 1
		local angle, rotation = math.rad(state.angle) * sign, root.CFrame - root.CFrame.Position
		local autoRotate = humanoid.AutoRotate and humanoid or nil
		if autoRotate then pcall(function() humanoid.AutoRotate = false end) end
		pcall(function() root.CFrame = cframe.new(root.Position) * cframe.Angles(0, angle, 0) * rotation end)
		state.back = {t = now + 0.05, rot = rotation, hrp = root, cam = state.camFlick and angle or nil, ar = autoRotate}
		if state.camFlick then rotateCamera(angle, root.Position) end
		pcall(function() humanoid:ChangeState(enum.HumanoidStateType.Jumping) end)
		state.hops = (state.hops or 0) + 1
	end)
	context.section:Header("Wall Hop")
	context.section:ToggleKey({Text = "Wall Hop", Default = false, Callback = function(enabled) state.on = not not enabled end,
		Settings = function()
			context.section:Dropdown({Text = "Hop Mode", Options = {{code = "Press", label = "Press"}, {code = "Hold", label = "Hold"}},
				Default = "Press", Callback = function(value) if value == "Press" or value == "Hold" then state.mode = value end end})
			context.section:Slider({Text = "Flick Angle", Min = 30, Max = 180, Default = 90, Decimals = 0, Suffix = "В°",
				Callback = function(value) state.angle = tonumber(value) or 90 end})
			context.section:Toggle({Text = "Camera Flick", Default = false, Callback = function(value) state.camFlick = not not value end})
		end})
	return function()
		state.on = false
		if state.back and state.back.ar then pcall(function() state.back.ar.AutoRotate = true end) end
	end
end

function Movement.installGravity(context)
	local environment = context.environment
	local section = context.section
	local state = {on = false, value = 196, applied = false, hipOn = false, hip = 4}

	local function applyGravity()
		if state.on then
			if math.abs(context.workspace.Gravity - state.value) > 0.01 then
				context.workspace.Gravity = state.value
			end
			state.applied = true
			return
		end

		if state.applied then
			state.applied = false
			local base = rawget(environment.getgenv(), "__pulseWorldBase")
			context.workspace.Gravity = type(base) == "table" and tonumber(base.Gravity) or 196.2
		end
	end
	local function applyHip()
		local character = context.player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")

		if state.hipOn and humanoid then
			if state.humanoid ~= humanoid then
				state.humanoid, state.hipBase = humanoid, humanoid.HipHeight
			end
			if math.abs(humanoid.HipHeight - state.hip) > 0.01 then humanoid.HipHeight = state.hip end
			return
		end
		if not state.hipOn and state.humanoid then
			if state.humanoid == humanoid and state.hipBase then
				pcall(function() humanoid.HipHeight = state.hipBase end)
			end
			state.humanoid, state.hipBase = nil, nil
		end
	end

	section:ToggleKey({Text = "Gravity", Default = false, Callback = function(enabled)
		state.on = not not enabled
		applyGravity()
	end, Settings = function()
		section:Slider({Text = "Gravity Value", Min = 5, Max = 400, Default = 196, Decimals = 0,
			Callback = function(value)
				state.value = tonumber(value) or 196
				applyGravity()
			end})
	end})
	section:Toggle({Text = "Hip Height", Default = false, Callback = function(enabled)
		state.hipOn = not not enabled
		applyHip()
	end, Settings = function()
		section:Slider({Text = "Hip Height Value", Min = 0, Max = 30, Default = 4, Decimals = 1,
			Callback = function(value)
				state.hip = tonumber(value) or 4
				applyHip()
			end})
	end})
	if context.isAlive then
		environment.task.spawn(function()
			while context.isAlive() do
				environment.task.wait(0.5)
				pcall(applyGravity)
				pcall(applyHip)
			end
		end)
	end

	return function()
		state.on, state.hipOn = false, false
		pcall(applyGravity)
		pcall(applyHip)
	end
end

local Appearance = {}
function Appearance.installXray(context)
	local environment = context.environment
	local globals = environment.getgenv()
	local settings = context.configuration.xray
	local original = {}
	local queue, index = {}, 1

	pcall(function()
		if type(globals.__pulseXrayOrig) ~= "table" then return end
		for part, transparency in pairs(globals.__pulseXrayOrig) do
			pcall(function() if part.Parent then part.Transparency = transparency end end)
		end
	end)
	globals.__pulseXrayOrig = original
	local function eligible(part)
		if not part:IsA("BasePart") or part:IsA("Terrain") or part.Transparency >= 1 then return false end
		local model = part:FindFirstAncestorWhichIsA("Model")
		while model do
			if context.players:GetPlayerFromCharacter(model) then return false end
			model = model.Parent and model.Parent:FindFirstAncestorWhichIsA("Model") or nil
		end
		return true
	end
	local function opacity(value)
		return value + (1 - value) * settings.strength
	end
	local function refresh()
		for part, transparency in pairs(original) do
			if part.Parent then
				part.Transparency = opacity(transparency)
			else
				original[part] = nil
			end
		end
	end
	local function restore()
		for part, transparency in pairs(original) do
			if part.Parent then part.Transparency = transparency end
			original[part] = nil
		end
		queue, index = {}, 1
	end

	context.connect(context.runService.Heartbeat, function()
		if index > #queue then return end
		if not settings.on then
			queue, index = {}, 1
			return
		end

		local processed = 0
		while index <= #queue and processed < 180 do
			local part = queue[index]
			index += 1
			processed += 1
			if part and part.Parent and original[part] == nil and eligible(part) then
				original[part] = part.Transparency
				part.Transparency = opacity(part.Transparency)
			end
		end
		if index > #queue then queue, index = {}, 1 end
	end)
	context.connect(context.workspace.DescendantAdded, function(part)
		if settings.on and part:IsA("BasePart") then table.insert(queue, part) end
	end)
	context.section:Toggle({Text = "X-Ray", Default = context.defaults.xray.on, Callback = function(enabled)
		settings.on = enabled
		if enabled then queue, index = context.workspace:GetDescendants(), 1 else restore() end
	end, Settings = function()
		context.section:Slider({Text = "X-Ray Strength", Min = 10, Max = 100,
			Default = math.floor(settings.strength * 100 + 0.5), Decimals = 0, Suffix = "%", Callback = function(value)
				settings.strength = value / 100
				if settings.on then refresh() end
			end})
	end})

	return restore
end

local AntiAim = {}

function AntiAim.initialize(configuration)
	if type(configuration.fakepos) ~= "table" then configuration.fakepos = {} end
	local settings = configuration.fakepos
	local version = tonumber(settings.v) or 0
	if tonumber(settings.power) == nil or version < 3 then settings.power = 5 end
	if settings.vel == nil then settings.vel = true end
	if settings.md == nil then settings.md = true end
	if settings.side == nil or version < 4 then settings.side = true end
	if version < 5 then settings.mode, settings.dir, settings.smart, settings.power = "Desync", "Random", true, 10 end
	if settings.mode ~= "Desync" and settings.mode ~= "Prediction" then settings.mode = "Desync" end
	if type(settings.dir) ~= "string" then settings.dir = "Random" end
	if settings.smart == nil then settings.smart = true end
	settings.v, settings.on = 5, false
	return settings
end

function AntiAim.bindCharacter(state, character)
	local context, environment = state.context, state.context.environment
	state.character, state.active = character, false
	for _, connection in state.characterConnections do pcall(function() connection:Disconnect() end) end
	state.characterConnections = {}

	if character then
		local function onTool(tool)
			if tool:IsA("Tool") then state.toolAt = environment.os.clock() end
		end
		table.insert(state.characterConnections, context.connect(character.ChildAdded, onTool))
		table.insert(state.characterConnections, context.connect(character.ChildRemoved, onTool))
	end
	state.savedVelocity, state.spoofVelocity, state.savedDirection, state.spoofDirection = nil, nil, nil, nil
	state.savedFrame, state.spoofFrame = nil, nil
	state.root = character and character:FindFirstChild("HumanoidRootPart") or nil
	state.humanoid = character and character:FindFirstChildOfClass("Humanoid") or nil
end

function AntiAim.restore(state)
	state.active = false
	local root, humanoid = state.root, state.humanoid
	if state.savedFrame and state.spoofFrame and root and root.Parent then
		local current = root.CFrame
		if (current.Position - state.spoofFrame.Position).Magnitude < 0.01
			and current.LookVector:Dot(state.spoofFrame.LookVector) > 0.9999 then root.CFrame = state.savedFrame end
	end
	if state.spoofVelocity and state.savedVelocity and root and root.Parent then
		local current = root.AssemblyLinearVelocity
		local spoofDistance, originalDistance = (current - state.spoofVelocity).Magnitude, (current - state.savedVelocity).Magnitude
		if spoofDistance < 0.05 then root.AssemblyLinearVelocity = state.savedVelocity end
		if spoofDistance >= 0.05 and spoofDistance < originalDistance then
			local vector = state.context.environment.Vector3
			root.AssemblyLinearVelocity = vector.new(state.savedVelocity.X, math.min(current.Y, state.savedVelocity.Y), state.savedVelocity.Z)
			state.leakFix = (state.leakFix or 0) + 1
		end
	end
	if state.spoofDirection and state.savedDirection and humanoid and humanoid.Parent then
		if (humanoid.MoveDirection - state.spoofDirection).Magnitude < 0.05 then humanoid:Move(state.savedDirection, false) end
	end
	state.savedVelocity, state.spoofVelocity, state.savedDirection, state.spoofDirection = nil, nil, nil, nil
	state.savedFrame, state.spoofFrame = nil, nil
	state.restores += 1
end

function AntiAim.tryRestore(state)
	if not state.active then return end
	local ok = pcall(AntiAim.restore, state)
	if ok then return end
	state.active = false
	state.savedVelocity, state.spoofVelocity, state.savedDirection, state.spoofDirection = nil, nil, nil, nil
	state.savedFrame, state.spoofFrame = nil, nil
end

function AntiAim.ownedMover(state)
	local root = state.root
	if not root or not root.Parent then return false end
	for _, child in root:GetChildren() do
		if child.Name == "PulseFarmBV" or child.Name == "PulseFarmBG" or child:GetAttribute("PulseMine") then return true end
	end
	return false
end

function AntiAim.busy(state, now)
	local globals = state.context.environment.getgenv()
	if now < (tonumber(globals.__pulseShotHold) or 0) or now - (state.toolAt or 0) < 0.35 then return true end
	if globals.__pulseFlyActive or globals.__pulseManualFling or globals.__pulseTouchFlinging or globals.__pulseFlingTargetChar then return true end
	if globals.__pulseInvis and globals.__pulseInvis.active then return true end
	if (tonumber(globals.__pulseBombJumpUntil) or 0) > now then return true end
	local farm = globals.__pulseFarmAPI
	if farm and farm.getEnabled and farm.getEnabled() then return true end
	return state.hasMover
end

function AntiAim.threat(state, position)
	local context = state.context
	local roles = context.roles()
	if type(roles) ~= "table" then return nil end
	local own = roles[context.player.Name]
	local murderer = own ~= nil and tostring(own.Role) == "Murderer"
	local closest, distance

	for _, player in context.players:GetPlayers() do
		if player == context.player then continue end
		local role = roles[player.Name]
		if not role or role.Dead == true or role.Killed == true then continue end
		local name = tostring(role.Role)
		if murderer and name ~= "Sheriff" and name ~= "Hero" then continue end
		if not murderer and name ~= "Murderer" then continue end
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if not root then continue end
		local current = (root.Position - position).Magnitude
		if not distance or current < distance then closest, distance = root, current end
	end
	return closest
end

function AntiAim.spoofVector(state, now, power)
	local vector, settings = state.context.environment.Vector3, state.cfg
	local function random() return math.random() * 2 - 1 end
	if settings.dir == "Underground" then return vector.new(random() * power * 0.15, -power, random() * power * 0.15) end
	if settings.dir == "Sky" then return vector.new(random() * power * 0.15, power, random() * power * 0.15) end
	if settings.dir == "Spin" then
		state.angle = (state.angle + 0.9 + math.random() * 0.6) % (2 * math.pi)
		return vector.new(math.cos(state.angle) * power, random() * power * 0.35, math.sin(state.angle) * power)
	end
	if settings.dir == "Jitter" then
		if not state.jitterDirection or now >= state.jitterUntil then
			local direction = vector.new(random(), random() * 0.4, random())
			state.jitterDirection = direction.Magnitude > 0.1 and direction.Unit or vector.xAxis
			state.jitterUntil = now + 0.25 + math.random() * 0.25
		end
		state.flip = -state.flip
		return state.jitterDirection * (power * 1.6 * state.flip)
	end
	return vector.new((math.random() < 0.5 and -1 or 1) * power, random() * power,
		(math.random() < 0.5 and -1 or 1) * power)
end

function AntiAim.nearCoin(state, position, now)
	local context = state.context
	if now - state.coinAt > 1 or not (state.coinContainer and state.coinContainer.Parent) then
		state.coinAt, state.coinContainer = now, nil
		for _, child in context.workspace:GetChildren() do
			local container = child:FindFirstChild("CoinContainer")
			if container then state.coinContainer = container; break end
		end
		if state.coinContainer then state.coinParams.FilterDescendantsInstances = {state.coinContainer} end
	end
	if not state.coinContainer then return false end
	return #context.workspace:GetPartBoundsInRadius(position, state.coinR or 14, state.coinParams) > 0
end

function AntiAim.shouldPause(state, character, position, now)
	if now - state.pauseAt < 0.08 then return state.pauseValue end
	state.pauseAt = now
	local context, environment = state.context, state.context.environment
	local knife, gun = character:FindFirstChild("Knife"), character:FindFirstChild("Gun")
	local pause = (knife or gun) and context.inputService:IsMouseButtonPressed(environment.Enum.UserInputType.MouseButton1) or false
	if knife and not pause then
		local globals = environment.getgenv()
		pause = globals.__pulseKillAuraOn or globals.__pulseGetKillAll and globals.__pulseGetKillAll() or false
		if not pause then
			for _, player in context.players:GetPlayers() do
				if player == context.player then continue end
				local target = player.Character
				local root = target and target:FindFirstChild("HumanoidRootPart")
				local humanoid = target and target:FindFirstChildOfClass("Humanoid")
				if root and humanoid and humanoid.Health > 0 and (root.Position - position).Magnitude < (state.stabR or 16) then
					pause = true
					break
				end
			end
		end
	end
	if not pause then
		local ok, near = pcall(AntiAim.nearCoin, state, position, now)
		pause = ok and near or false
	end
	state.pauseValue = pause
	return pause
end

function AntiAim.desync(state, character, position, now)
	local context, settings = state.context, state.cfg
	local role = context.roles()[context.player.Name]
	if not role or role.Dead == true or role.Killed == true then state.mode = "idle"; return end
	if settings.smart ~= false and AntiAim.shouldPause(state, character, position, now) then state.mode = "pause"; return end

	local vector = context.environment.Vector3
	local power = 32767 * math.clamp(tonumber(settings.power) or 10, 1, 10) / 10
	local spoof = AntiAim.spoofVector(state, now, power)
	state.active = true
	state.savedVelocity = state.root.AssemblyLinearVelocity
	state.spoofVelocity = vector.new(math.clamp(spoof.X, -32767, 32767), math.clamp(spoof.Y, -32767, 32767),
		math.clamp(spoof.Z, -32767, 32767))
	state.root.AssemblyLinearVelocity = state.spoofVelocity
	if context.environment.sethiddenproperty then pcall(context.environment.sethiddenproperty, state.root, "NetworkIsSleeping", false) end

	if settings.md ~= false then
		if not state.direction or now >= state.directionUntil then
			local angle = math.random() * 2 * math.pi
			state.direction = vector.new(math.cos(angle), 0, math.sin(angle))
			state.directionUntil = now + 0.15 + math.random() * 0.3
		end
		state.savedDirection, state.spoofDirection = state.humanoid.MoveDirection, state.direction
		state.humanoid:Move(state.spoofDirection, false)
	end
	state.mode, state.desyncAt, state.frames = "desync", now, state.frames + 1
end

function AntiAim.predict(state, position, now)
	local context, settings = state.context, state.cfg
	local environment, vector = context.environment, context.environment.Vector3
	state.mode = "prediction"
	if now >= state.threatAt then
		state.threatAt = now + 0.25
		local ok, threat = pcall(AntiAim.threat, state, position)
		state.threat = ok and threat or nil
		if not state.threat and environment.typeof(state.force) == "Instance" and state.force.Parent then state.threat = state.force end
	end
	if not state.threat or not state.threat.Parent then return end

	local delta = position - state.threat.Position
	delta = vector.new(delta.X, 0, delta.Z)
	if delta.Magnitude < 0.5 then return end
	local direction = delta.Unit
	local side = vector.new(-direction.Z, 0, direction.X)
	local velocity, frame = state.root.AssemblyLinearVelocity, state.root.CFrame
	local horizontal = vector.new(velocity.X, 0, velocity.Z)
	local lateral = horizontal:Dot(side)
	local facing = frame.LookVector:Dot(side) >= 0 and side or -side
	if math.abs(lateral) > 3 then
		state.side = lateral > 0 and -1 or 1
		state.sideUntil = now + 0.25 + math.random() * 0.35
	end
	if math.abs(lateral) <= 3 and settings.side ~= false and now >= state.sideUntil then state.side = facing:Dot(side) > 0 and 1 or -1 end
	if math.abs(lateral) <= 3 and settings.side == false and now >= state.sideUntil then
		state.side = math.random() < 0.5 and -1 or 1
		state.sideUntil = now + 0.6 + math.random() * 1.2
	end

	local spoofDirection = side * state.side
	local speed = math.max(10 + math.clamp(tonumber(settings.power) or 5, 1, 10) * 9, horizontal.Magnitude)
	state.active = true
	if settings.vel ~= false then
		state.savedVelocity = velocity
		state.spoofVelocity = vector.new(spoofDirection.X * speed, velocity.Y, spoofDirection.Z * speed)
		state.root.AssemblyLinearVelocity = state.spoofVelocity
	end
	if settings.md ~= false then
		state.savedDirection, state.spoofDirection = state.humanoid.MoveDirection, spoofDirection
		state.humanoid:Move(spoofDirection, false)
	end
	if settings.side ~= false then
		local fake = environment.CFrame.lookAt(frame.Position, frame.Position + facing)
		local muzzle = rawget(environment.getgenv(), "__pulseMuzzle")
		if muzzle and muzzle.poseClear and not muzzle.poseClear(fake) then
			local opposite = environment.CFrame.lookAt(frame.Position, frame.Position - facing)
			fake = muzzle.poseClear(opposite) and opposite or nil
			state.sideSkips = (state.sideSkips or 0) + (fake and 0 or 1)
		end
		if fake then
			state.savedFrame, state.spoofFrame = frame, fake
			state.root.CFrame = fake
			state.sideFrames, state.sideAt, state.fakeCF = (state.sideFrames or 0) + 1, now, fake
		end
	end
	state.frames += 1
end

function AntiAim.step(state)
	local context, settings = state.context, state.cfg
	if state.active or not settings.on then return end
	if settings.mode == "Prediction" and settings.vel == false and settings.md == false and settings.side == false then return end

	local character = context.player.Character
	if character ~= state.character then AntiAim.bindCharacter(state, character) end
	if not (state.root and state.root.Parent) then state.root = character and character:FindFirstChild("HumanoidRootPart") or nil end
	if not (state.humanoid and state.humanoid.Parent) then state.humanoid = character and character:FindFirstChildOfClass("Humanoid") or nil end
	local root, humanoid = state.root, state.humanoid
	if not root or not humanoid or humanoid.Health <= 0 or humanoid.Sit or state.invalidStates[humanoid:GetState()] then return end

	local now = context.environment.os.clock()
	if now >= state.moverAt then state.moverAt, state.hasMover = now + 0.1, AntiAim.ownedMover(state) end
	if AntiAim.busy(state, now) then state.mode = "busy"; return end
	if settings.mode ~= "Prediction" then AntiAim.desync(state, character, root.Position, now); return end
	AntiAim.predict(state, root.Position, now)
end

function AntiAim.controls(state, section)
	local settings = state.cfg
	section:Header("Anti-Aim")
	section:Toggle({Text = "Anti Aim", Default = false, Callback = function(value) settings.on = not not value end, Settings = function()
		section:Dropdown({Text = "AA Mode", Default = settings.mode, Options = {{code = "Desync", label = "Desync"},
			{code = "Prediction", label = "Prediction"}}, Callback = function(value)
			if value == "Desync" or value == "Prediction" then settings.mode = value end
		end})
		section:Dropdown({Text = "Direction", Default = settings.dir, Options = {{code = "Random", label = "Random"},
			{code = "Jitter", label = "Jitter"}, {code = "Spin", label = "Spin"}, {code = "Underground", label = "Underground"},
			{code = "Sky", label = "Sky"}}, Callback = function(value) if type(value) == "string" then settings.dir = value end end})
		section:Slider({Text = "Spoof Strength", Min = 1, Max = 10, Default = settings.power, Decimals = 0,
			Callback = function(value) settings.power = value end})
		section:Toggle({Text = "Smart Pause", Default = settings.smart ~= false, Callback = function(value) settings.smart = not not value end})
		section:Toggle({Text = "Spoof Velocity", Default = settings.vel == true, Callback = function(value) settings.vel = not not value end})
		section:Toggle({Text = "Spoof Move Direction", Default = settings.md == true, Callback = function(value) settings.md = not not value end})
		section:Toggle({Text = "Side Profile", Default = settings.side == true, Callback = function(value) settings.side = not not value end})
	end})
end

function AntiAim.install(context)
	local environment, globals = context.environment, context.environment.getgenv()
	local settings = AntiAim.initialize(context.configuration)
	local invalid = environment.Enum.HumanoidStateType
	local state = {context = context, cfg = settings, frames = 0, restores = 0, side = 1, sideUntil = 0, threatAt = 0,
		angle = 0, flip = 1, jitterUntil = 0, directionUntil = 0, pauseAt = 0, pauseValue = false, coinAt = -10,
		moverAt = 0, hasMover = false, active = false, characterConnections = {}, invalidStates = {}}
	for _, name in {"Dead", "Seated", "Climbing", "Physics", "PlatformStanding", "Ragdoll", "FallingDown", "Swimming", "GettingUp"} do
		state.invalidStates[invalid[name]] = true
	end
	state.coinParams = environment.OverlapParams.new()
	state.coinParams.FilterType = environment.Enum.RaycastFilterType.Include
	globals.__pulseFakePos = {active = false, off = environment.Vector3.zero}
	globals.__pulseAntiAim = state

	context.connect(context.runService.Heartbeat, function()
		AntiAim.tryRestore(state)
		if settings.on then environment.task.defer(function()
			if not pcall(AntiAim.step, state) then AntiAim.tryRestore(state) end
		end) end
	end)
	context.connect(context.runService.PreSimulation, function() AntiAim.tryRestore(state) end)
	pcall(function() context.runService:UnbindFromRenderStep("PulseFakePos") end)
	pcall(function() context.runService:BindToRenderStep("PulseFakePos", environment.Enum.RenderPriority.First.Value, function() AntiAim.tryRestore(state) end) end)
	context.connect(context.player.CharacterAdded, function(character) AntiAim.bindCharacter(state, character) end)
	if context.player.Character then AntiAim.bindCharacter(state, context.player.Character) end
	AntiAim.controls(state, context.section)
	return state, function()
		AntiAim.tryRestore(state)
		settings.on = false
		for _, connection in state.characterConnections do pcall(function() connection:Disconnect() end) end
		pcall(function() context.runService:UnbindFromRenderStep("PulseFakePos") end)
		globals.__pulseFakePos.active, globals.__pulseFakePos.off = false, environment.Vector3.zero
	end
end

local RoleData = {}

function RoleData.infer(player)
	local character = player.Character
	if not character then return end

	for _, tool in ipairs(character:GetChildren()) do
		if not tool:IsA("Tool") then
			continue
		end

		local name = string.lower(tool.Name)
		if string.find(name, "knife", 1, true) then return "Murderer" end
		if string.find(name, "gun", 1, true) then return "Sheriff" end
	end
end

function RoleData.source(context)
	local state = context.state
	if state.source then return state.source end

	local storage = context.storage
	local function fromFolder(folder)
		return RoleData._load(context.environment, folder and folder:FindFirstChild("CurrentRoundClient"))
	end

	state.source = fromFolder(storage:FindFirstChild("Modules"))
		or RoleData._load(context.environment, storage:FindFirstChild("CurrentRoundClient"))
		or fromFolder(storage:FindFirstChild("Client"))

	if state.source then return state.source end

	local modules = storage:FindFirstChild("Modules")
	local client = modules and modules:FindFirstChild("Client")
	state.source = fromFolder(client)

	return state.source
end

function RoleData.refresh(context)
	local state = context.state
	local source = RoleData.source(context)

	if source then
		local ok, roles = context.environment.pcall(function() return source.GetLatestPlayerData() end)
		if ok and type(roles) == "table" then state.roles = roles end
		return
	end

	local roles = {}
	for _, player in ipairs(context.players:GetPlayers()) do
		local role = RoleData.infer(player)
		if not role then
			continue
		end

		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local dead = humanoid and humanoid.Health <= 0 or false
		roles[player.Name] = {Role = role, Dead = dead, Killed = false}
	end

	state.roles = roles
end

function RoleData._load(environment, module)
	if not module or not module:IsA("ModuleScript") then return end

	local ok, source = environment.pcall(environment.require, module)
	if not ok or type(source) ~= "table" or type(source.GetLatestPlayerData) ~= "function" then return end

	return source
end

local RoleCache = {}

function RoleCache.create(context)
	local environment = context.environment
	local state = context.state
	state.refreshing = false
	state.lastRefresh = 0

	return function()
		if not state.refreshing and environment.os.clock() - state.lastRefresh >= 0.25 then
			state.refreshing = true
			environment.task.spawn(function()
				environment.pcall(context.refresh)
				state.lastRefresh = environment.os.clock()
				state.refreshing = false
			end)
		end

		return state.roles
	end
end

function RoleData.create(context)
	local state = {roles = {}}
	local data = {environment = context.environment, storage = context.storage, players = context.players, state = state}
	local getRoles = RoleCache.create({
		environment = context.environment, state = state,
		refresh = function() RoleData.refresh(data) end,
	})

	return getRoles, state
end

local function watchDrops(context)
	local workspace = context.workspace
	local drops = setmetatable({}, {__mode = "k"})
	local watching = false
	local function remember(part)
		if part.Name == "GunDrop" and part:IsA("BasePart") then
			drops[part] = true
		end
	end
	local function findDrop()
		if not watching then
			watching = true
			context.connect(workspace.DescendantAdded, remember)
			for _, part in ipairs(workspace:GetDescendants()) do remember(part) end
		end
		for part in pairs(drops) do
			if part.Parent and part.Name == "GunDrop" and part:IsDescendantOf(workspace) then return part end
			drops[part] = nil
		end
		return nil
	end
	return {findDrop = findDrop}
end

local TradeValues = {}
TradeValues.rarities = {godlies = "Godly", ancients = "Ancient", legendaries = "Legendary", rares = "Rare", uncommons = "Uncommon", commons = "Common", vintages = "Classic"}

function TradeValues.normalize(value)
	return (string.lower(tostring(value or "")):gsub("[^%w]", ""))
end

function TradeValues.assetId(value)
	local id
	for match in tostring(value or ""):gmatch("%d%d%d%d%d+") do id = match end
	return id
end

function TradeValues.candidates(index, name, category, chroma)
	local result = {}
	local function eligible(entry)
		local item = entry.item
		if entry.kind == "p" then return (item.Chroma == true) == chroma and (category == "pets" or category == "chromas") end
		if category == "pets" then return false end
		if chroma then return item.Chroma == true end
		if item.Chroma then return false end
		if category == "misc" then return item.ItemType == "Misc" or item.Rarity == "Christmas" or item.Rarity == "Halloween" end
		return item.Rarity == TradeValues.rarities[category]
	end
	local prefix = category == "pets" and "pet:" or ""
	for _, entry in ipairs(index[prefix .. TradeValues.normalize(name)] or {}) do if eligible(entry) then table.insert(result, entry) end end
	if chroma and #result == 0 then
		for _, entry in ipairs(index["pet:" .. TradeValues.normalize(name)] or {}) do if eligible(entry) then table.insert(result, entry) end end
	end
	return result
end

function TradeValues.filter(entries, predicate)
	local filtered = {}
	for _, entry in ipairs(entries) do if predicate(entry.item) then table.insert(filtered, entry) end end
	return #filtered > 0 and filtered or entries
end

function TradeValues.build(items, database, yieldTask)
	if type(database) ~= "table" or type(database.Item) ~= "table" then return nil end
	local weapons, pets = database.Item, type(database.Pets) == "table" and database.Pets or {}
	local index, petEntries = {}, {}
	local function addIndex(name, entry)
		index[name] = index[name] or {}
		table.insert(index[name], entry)
	end
	for id, item in pairs(weapons) do
		if type(item) ~= "table" then continue end
		local name = tostring(item.ItemName or item.Name or "")
		local entry = {kind = "i", id = tostring(id), item = item}
		addIndex(TradeValues.normalize(name), entry)
		local withoutYear = name:gsub("%s*%d%d%d%d%s*$", "")
		if withoutYear ~= name then addIndex(TradeValues.normalize(withoutYear), entry) end
	end
	for id, item in pairs(pets) do
		if type(item) ~= "table" then continue end
		local entry = {kind = "p", id = tostring(id), item = item}
		addIndex("pet:" .. TradeValues.normalize(item.Name), entry)
		table.insert(petEntries, entry)
	end
	local byKey, count = {}, 0
	for itemIndex, value in ipairs(items) do
		if yieldTask and itemIndex % 150 == 0 then yieldTask() end
		local category, amount = value.c, tonumber(value.v)
		if type(category) ~= "string" or not amount then continue end
		local name, kind = tostring(value.n or ""), nil
		local base, suffix = name:match("^(.-)%s*%((%a+)%)%s*$")
		if base and (suffix == "Knife" or suffix == "Gun") then name, kind = base, suffix end
		local year = value.y
		base, suffix = name:match("^(.-)%s*%((%d%d%d%d)%)%s*$")
		if base then name, year = base, suffix end
		if not year and value.o then year = tostring(value.o):match("(20%d%d)") end
		local chroma = category == "chromas"
		if chroma then name = name:gsub("^Chroma%s+", ""):gsub("^C%.%s+", "") end
		local aliases = {name}
		local wrapping = name:match("^(%a+) Papers$")
		if wrapping then table.insert(aliases, "Box of " .. wrapping .. " Wrapping Paper") end
		if name == "Ultra Wrap" then table.insert(aliases, "Box of Ultra Wrapping Paper") end
		if name:sub(-1) == "s" then table.insert(aliases, name:sub(1, -2)) end
		if category == "legendaries" then
			local short = name:match("^%S+%s+(.+)$")
			if short then table.insert(aliases, short) end
		end
		local matches = {}
		for _, alias in ipairs(aliases) do
			matches = TradeValues.candidates(index, alias, category, chroma)
			if #matches > 0 then break end
		end
		if category == "pets" and year then
			local correct = {}
			for _, entry in ipairs(matches) do if tostring(entry.item.Year or "") == tostring(year) then table.insert(correct, entry) end end
			if #correct == 0 then
				local prefix = TradeValues.normalize(name)
				for _, entry in ipairs(petEntries) do
					if TradeValues.normalize(entry.id):sub(1, #prefix) == prefix and tostring(entry.item.Year or "") == tostring(year) and not entry.item.Chroma then
						table.insert(correct, entry)
					end
				end
			end
			if #correct > 0 then matches = correct end
		end
		if kind then matches = TradeValues.filter(matches, function(item) return item.ItemType == kind end) end
		if #matches > 1 and value.cl then matches = TradeValues.filter(matches, function(item) return item.Rarity == value.cl end) end
		if #matches > 1 then
			local previous = matches
			if year then matches = TradeValues.filter(matches, function(item) return tostring(item.Year or "") == tostring(year) end) end
			if matches == previous then matches = TradeValues.filter(matches, function(item) return not item.Year end) end
		end
		if #matches > 1 then
			local previous = matches
			if value.e then matches = TradeValues.filter(matches, function(item) return tostring(item.Event or "") == value.e end) end
			if matches == previous then matches = TradeValues.filter(matches, function(item) return not item.Event end) end
		end
		for _, entry in ipairs(matches) do
			local key = entry.kind .. ":" .. entry.id
			local previous = byKey[key]
			if not previous then count += 1 end
			if not previous or previous.n >= #matches then byKey[key] = {v = amount, n = #matches} end
		end
	end
	local icon, chromaOf, byName = {}, {}, {}
	local function addIcon(item, key)
		local image = TradeValues.assetId(item.Image)
		if image and not icon[image] then icon[image] = key end
	end
	for id, item in pairs(weapons) do if type(item) == "table" then addIcon(item, "i:" .. tostring(id)) end end
	for id, item in pairs(weapons) do
		if type(item) == "table" and not item.Chroma and item.ItemID then
			local key = tostring(item.ItemID)
			if not icon[key] then icon[key] = "i:" .. tostring(id) end
		end
	end
	for id, item in pairs(pets) do if type(item) == "table" then addIcon(item, "p:" .. tostring(id)) end end
	for _, group in ipairs({{kind = "i", items = weapons, field = "ItemName"}, {kind = "p", items = pets, field = "Name"}}) do
		local regular = {}
		for id, item in pairs(group.items) do
			if type(item) ~= "table" or item.Chroma then continue end
			local key = TradeValues.normalize(item[group.field]) .. (group.kind == "i" and "|" .. tostring(item.ItemType) or "")
			if not regular[key] then regular[key] = group.kind .. ":" .. tostring(id) end
		end
		for id, item in pairs(group.items) do
			if type(item) ~= "table" then continue end
			local key = group.kind .. ":" .. tostring(id)
			local name = TradeValues.normalize(item[group.field])
			if item.Chroma then
				local base = regular[name .. (group.kind == "i" and "|" .. tostring(item.ItemType) or "")]
				if base then chromaOf[base] = key end
			end
			if byKey[key] then
				byName[name] = byName[name] or {}
				table.insert(byName[name], {key = key, chroma = item.Chroma == true})
			end
		end
	end
	return {byKey = byKey, icon = icon, chromaOf = chromaOf, byName = byName, n = count}
end

function TradeValues.format(value)
	if value >= 1000000 then return string.format("%.2fM", value / 1000000) end
	if value >= 10000 then return string.format("%.1fK", value / 1000) end
	if value >= 1000 then return string.format("%.2fK", value / 1000) end
	if value >= 100 then return tostring(math.floor(value + 0.5)) end
	if value >= 10 then return (string.format("%.1f", value):gsub("%.0$", "")) end
	return (string.format("%.2f", value):gsub("%.?0+$", ""))
end

function TradeValues.verdict(give, get)
	local difference = get - give
	if math.abs(difference) <= math.max(0.02 * math.max(give, get), 0.005) then return "even", nil end
	local sign = difference > 0 and "+" or "-"
	local percent = give > 0 and math.floor(math.abs(difference) / math.max(give, 0.0001) * 100 + 0.5) or nil
	return difference > 0 and "win" or "loss", sign .. TradeValues.format(math.abs(difference)) .. (percent and "  " .. sign .. math.min(percent, 99999) .. "%" or "")
end

function TradeValues.valueOf(state, tile, name)
	local mapped = state.mapped
	if not mapped then return nil end
	local tags = tile:FindFirstChild("Tags")
	local tag = tags and tags:FindFirstChild("Chroma")
	local chroma = tag ~= nil and tag.Visible == true
	local container = tile:FindFirstChild("Container")
	local icon = container and container:FindFirstChild("Icon")
	local id = icon and TradeValues.assetId(icon.Image)
	local key = id and mapped.icon[id]
	if key and chroma then key = mapped.chromaOf[key] or key end
	if key and mapped.byKey[key] then return mapped.byKey[key].v end
	for _, candidate in ipairs(mapped.byName[TradeValues.normalize(name)] or {}) do
		if candidate.chroma == chroma and mapped.byKey[candidate.key] then return mapped.byKey[candidate.key].v end
	end
	return nil
end

function TradeValues.database(state)
	local env = state.context.environment
	local ok, result = pcall(function()
		local database = state.context.storage:FindFirstChild("Database")
		local module = database and database:FindFirstChild("Sync")
		if module then return env.require(module) end
	end)
	return ok and result or nil
end

function TradeValues.readCache(state)
	local context, env = state.context, state.context.environment
	local ok, value = pcall(function()
		if not env.isfile("PulseHub/sv_values.json") then return nil end
		return context.http:JSONDecode(env.readfile("PulseHub/sv_values.json"))
	end)
	if not ok or type(value) ~= "table" or type(value.items) ~= "table" or not tonumber(value.t) then return nil end
	return value
end

function TradeValues.accept(state, timestamp, items, source)
	local mapping = TradeValues.build(items, TradeValues.database(state), state.context.environment.task.wait)
	if not mapping or mapping.n <= 300 then return false end
	state.mapped, state.status = mapping, "ok"
	state.t, state.n, state.src = tonumber(timestamp) or os.time(), mapping.n, source
	return true
end

function TradeValues.load(state, force)
	if state.busy then return end
	if not force and state.status == "ok" and os.time() - state.t < 7200 then return end
	if not force and os.clock() < state.nextTry then return end
	state.busy = true
	state.context.environment.task.spawn(function()
		local loaded = false
		pcall(function()
			local cached = TradeValues.readCache(state)
			if cached and not force and os.time() - cached.t < 7200 and state.status ~= "ok" then
				loaded = TradeValues.accept(state, cached.t, cached.items, "cache")
				if loaded then return end
			end
			if cached and (state.status ~= "ok" or cached.t > state.t) then loaded = TradeValues.accept(state, cached.t, cached.items, "old") end
		end)
		if loaded then state.tries, state.nextTry = 0, 0
		else
			if not state.mapped then state.status = "fail" end
			state.tries = math.min(state.tries + 1, 6)
			state.nextTry = os.clock() + 15 * 2 ^ state.tries
		end
		state.busy = false
	end)
end

function TradeValues.item(tile)
	local name = tile:FindFirstChild("ItemName")
	local label = name and name:FindFirstChild("Label")
	local text = label and label.Text or ""
	if text == "" or text:find("^Loading") then return nil, 1 end
	local container = tile:FindFirstChild("Container")
	local amount = container and container:FindFirstChild("Amount")
	local quantity = amount and amount:IsA("TextLabel") and tonumber(tostring(amount.Text):match("%d+")) or 1
	return text, quantity or 1
end

function TradeValues.label(state, parent, name, group)
	local env = state.context.environment
	local label = parent:FindFirstChild(name)
	if label and (not label:IsA("TextLabel") or label:GetAttribute("st") ~= "troll") then label:Destroy(); label = nil end
	if not label then
		label = env.Instance.new("TextLabel")
		label.Name, label.BackgroundColor3, label.BackgroundTransparency = name, env.Color3.fromRGB(10, 10, 14), 0.15
		label.TextColor3, label.TextStrokeTransparency = env.Color3.new(1, 1, 1), 0.45
		label.TextXAlignment, label.Font, label.TextSize = env.Enum.TextXAlignment.Left, env.Enum.Font.GothamBold, 14
		label.BorderSizePixel, label.ZIndex = 0, 61
		label:SetAttribute("st", "troll")
		label.Parent = parent
	end
	state.labels[label] = group
	return label
end

function TradeValues.scale(object)
	local current, scale = object, 1
	while current and not current:IsA("LayerCollector") do
		local ok, item = pcall(current.FindFirstChildOfClass, current, "UIScale")
		if ok and item then scale *= item.Scale end
		current = current.Parent
	end
	return math.max(scale, 0.05)
end

function TradeValues.badge(state, tile, value, force, group)
	local env = state.context.environment
	local container = tile:FindFirstChild("Container") or tile
	local label = container:FindFirstChild("__PulseIV")
	if value == nil and not force then if label then label.Visible = false end; return end
	label = TradeValues.label(state, container, "__PulseIV", group)
	local size = math.clamp(math.floor(container.AbsoluteSize.Y / TradeValues.scale(container) * 0.19 + 0.5), 14, 24)
	local text = value ~= nil and TradeValues.format(value) or "?"
	label.Position, label.Size, label.TextSize = env.UDim2.fromOffset(3, 3), env.UDim2.fromOffset(math.max(size * 2, #text * size * 0.65 + 14), size), math.max(10, math.floor(size * 0.86 + 0.5))
	label.Text, label.Visible = " " .. text, true
	label.TextColor3 = value ~= nil and env.Color3.new(1, 1, 1) or env.Color3.fromRGB(184, 186, 196)
end

function TradeValues.offer(state, offer, group)
	local container = offer and offer:FindFirstChild("Container")
	if not container then return 0, 0, 0 end
	local total, known, count = 0, 0, 0
	for _, tile in ipairs(container:GetChildren()) do
		if not tile:IsA("GuiObject") then continue end
		local name, quantity
		if tile.Visible then name, quantity = TradeValues.item(tile) end
		if not name then TradeValues.badge(state, tile, nil, false, group); continue end
		local value = TradeValues.valueOf(state, tile, name)
		count += quantity
		if value ~= nil then total += value * quantity; known += quantity end
		TradeValues.badge(state, tile, value, true, group)
	end
	return total, known, count
end

function TradeValues.summary(state, offer, total, known, count, verdict)
	if not offer then return end
	local label = offer:FindFirstChild("__PulseSum")
	if count == 0 then
		if label then label.Visible = false end
		local verdictLabel = offer:FindFirstChild("__PulseVerdict")
		if verdictLabel then verdictLabel.Visible = false end
		return
	end
	local env = state.context.environment
	label = TradeValues.label(state, offer, "__PulseSum", "trade")
	label.Position, label.Size, label.TextSize = env.UDim2.new(0.5, 0, 0, 5), env.UDim2.fromOffset(115, 24), 14
	label.Text, label.Visible = " " .. TradeValues.format(total) .. (known < count and " +?" or ""), true
	local result = offer:FindFirstChild("__PulseVerdict")
	if not verdict then if result then result.Visible = false end; return end
	result = TradeValues.label(state, offer, "__PulseVerdict", "trade")
	result.Position, result.Size, result.TextSize = env.UDim2.new(0.5, 120, 0, 5), env.UDim2.fromOffset(140, 24), 14
	result.Text, result.Visible = " " .. verdict, true
end

function TradeValues.tiles(state, root, group)
	local total = 0
	if not root then return total end
	state.tileCache = state.tileCache or setmetatable({}, {__mode = "k"})
	local now, cached = os.clock(), state.tileCache[root]
	local interval = group == "tradeInventory" and 1.2 or 2
	if not cached or now - cached.at >= interval then
		cached = {at = now, tiles = {}}
		for _, child in ipairs(root:GetDescendants()) do
			if child.Name ~= "ItemName" or not child:IsA("GuiObject") then continue end
			local tile = child.Parent
			if tile and tile:FindFirstChild("Container") then table.insert(cached.tiles, tile) end
		end
		state.tileCache[root] = cached
	end
	for _, tile in ipairs(cached.tiles) do
		if not tile.Parent or tile.Visible == false then continue end
		local name, quantity = TradeValues.item(tile)
		local value = name and TradeValues.valueOf(state, tile, name) or nil
		if value ~= nil then total += value * quantity end
		TradeValues.badge(state, tile, value, false, group)
	end
	return total
end

function TradeValues.visible(object)
	local current = object
	while current and current:IsA("GuiObject") do
		if not current.Visible then return false end
		current = current.Parent
	end
	if current and current:IsA("ScreenGui") then return current.Enabled end
	return current ~= nil
end

function TradeValues.clear(state, group)
	for label, owner in pairs(state.labels) do
		if group and owner ~= group then continue end
		pcall(function() label:Destroy() end)
		state.labels[label] = nil
	end
end

function TradeValues.playerGui(state)
	return state.context.player:FindFirstChildOfClass("PlayerGui")
end

function TradeValues.tradeGui(state)
	local gui = TradeValues.playerGui(state)
	if not gui then return nil end
	for _, name in ipairs({"TradeGUI", "TradeGUI_Phone"}) do
		local screen = gui:FindFirstChild(name)
		local container = screen and screen.Enabled and screen:FindFirstChild("Container")
		local trade = container and container:FindFirstChild("Trade")
		if trade and trade.Visible ~= false then return screen, container, trade end
	end
	return nil
end

function TradeValues.inventoryGui(state)
	local gui = TradeValues.playerGui(state)
	if not gui then return nil end
	for _, name in ipairs({"MainGUI", "MainMobile"}) do
		local screen = gui:FindFirstChild(name)
		local game = screen and screen.Enabled and screen:FindFirstChild("Game")
		local inventory = game and game:FindFirstChild("Inventory")
		if inventory and TradeValues.visible(inventory) then return inventory, name == "MainMobile" end
	end
	return nil
end

function TradeValues.tradePanel(state, container, give, get, knownGive, countGive, knownGet, countGet, inventory)
	local env = state.context.environment
	local panel = container:FindFirstChild("__PulsePanel")
	if panel and (not panel:IsA("Frame") or panel:GetAttribute("v") ~= 4) then panel:Destroy(); panel = nil end
	if not panel then
		panel = env.Instance.new("Frame")
		panel.Name, panel.BackgroundTransparency, panel.BorderSizePixel, panel.ZIndex = "__PulsePanel", 1, 0, 40
		panel.Position, panel.Size = env.UDim2.new(0, 12, 0, 8), env.UDim2.new(0.5, -24, 0.25, -14)
		panel:SetAttribute("v", 4)
		panel.Parent = container
		for _, entry in ipairs({{"GiveL", "Left"}, {"GiveV", "Left"}, {"GiveS", "Left"},
			{"GetL", "Right"}, {"GetV", "Right"}, {"GetS", "Right"}, {"Src", "Right"}, {"Inv", "Left"}, {"Verdict", "Center"}}) do
			local label = env.Instance.new("TextLabel")
			label.Name, label.BackgroundTransparency, label.BorderSizePixel, label.ZIndex = entry[1], 1, 0, 42
			label.TextColor3, label.TextXAlignment, label.Font = env.Color3.new(1, 1, 1), env.Enum.TextXAlignment[entry[2]], env.Enum.Font.GothamBold
			label.Parent = panel
		end
		for _, name in ipairs({"GiveLine", "GetLine"}) do
			local line = env.Instance.new("Frame")
			line.Name, line.BackgroundColor3, line.BorderSizePixel, line.ZIndex = name, env.Color3.fromRGB(226, 46, 58), 0, 42
			if name == "GetLine" then line.AnchorPoint = env.Vector2.new(1, 0) end
			line.Parent = panel
		end
		local face = env.Instance.new("ImageLabel")
		face.Name, face.AnchorPoint, face.BackgroundTransparency, face.ZIndex = "Face", env.Vector2.new(0.5, 0.5), 1, 42
		face.Image, face.ScaleType, face.Parent = "rbxthumb://type=Asset&id=9631028060&w=150&h=150", env.Enum.ScaleType.Fit, panel
	end
	state.labels[panel] = "trade"
	local uiScale = TradeValues.scale(panel)
	local width, height = panel.AbsoluteSize.X / uiScale, panel.AbsoluteSize.Y / uiScale
	if width < 40 or height < 30 then return end
	local texts = {"YOU GIVE", "YOU GET", "WIN", "LOSS", "FAIR", "items", "no value", "inventory", "min", "h"}
	local kind, difference = TradeValues.verdict(give, get)
	local result = ({win = texts[3], loss = texts[4], even = texts[5]})[kind]
	local function countLabel(count, known)
		return tostring(count) .. " " .. texts[6] .. (count > known and " · " .. (count - known) .. " " .. texts[7] or "")
	end
	local scale, sideWidth = height / 120, width * 0.36
	local function place(name, x, y, w, h, size, text)
		local label = panel:FindFirstChild(name)
		label.Position, label.Size, label.TextSize, label.Text = env.UDim2.fromOffset(math.floor(x), math.floor(y)),
			env.UDim2.fromOffset(math.floor(w), math.floor(h)), math.max(8, math.floor(size)), text
	end
	place("GiveL", 0, 4 * scale, sideWidth, 15 * scale, 14 * scale, texts[1])
	place("GiveV", 0, 18 * scale, sideWidth, 42 * scale, 44 * scale, TradeValues.format(give))
	place("GiveS", 0, 68 * scale, sideWidth, 14 * scale, 13 * scale, countLabel(countGive, knownGive))
	place("GetL", width - sideWidth, 4 * scale, sideWidth, 15 * scale, 14 * scale, texts[2])
	place("GetV", width - sideWidth, 18 * scale, sideWidth, 42 * scale, 44 * scale, TradeValues.format(get))
	place("GetS", width - sideWidth, 68 * scale, sideWidth, 14 * scale, 13 * scale, countLabel(countGet, knownGet))
	local lineWidth = math.floor(math.min(72, sideWidth * 0.5))
	local giveLine, getLine = panel:FindFirstChild("GiveLine"), panel:FindFirstChild("GetLine")
	giveLine.Position, giveLine.Size = env.UDim2.fromOffset(0, math.floor(62 * scale)), env.UDim2.fromOffset(lineWidth, 3)
	getLine.Position, getLine.Size = env.UDim2.fromOffset(math.floor(width), math.floor(62 * scale)), env.UDim2.fromOffset(lineWidth, 3)
	local face = panel:FindFirstChild("Face")
	local faceSize = math.floor(math.min(58 * scale, width * 0.16))
	face.Size, face.Position = env.UDim2.fromOffset(faceSize, faceSize), env.UDim2.fromOffset(math.floor(width / 2), math.floor(38 * scale))
	face.ImageTransparency, face.Rotation = countGive + countGet == 0 and 0.55 or (kind == "loss" and 0.45 or 0), kind == "win" and -8 or 0
	local verdict = panel:FindFirstChild("Verdict")
	place("Verdict", width * 0.32, 84 * scale, width * 0.36, 24 * scale, 14 * scale,
		result .. (difference and "  " .. difference or ""))
	verdict.Visible = countGive + countGet > 0
	verdict.TextColor3 = kind == "win" and env.Color3.fromRGB(40, 196, 104) or kind == "loss" and env.Color3.fromRGB(226, 46, 58) or env.Color3.new(1, 1, 1)
	local age = math.max(0, os.time() - state.t)
	local source = state.t > 0 and "supremevalues · " .. (age < 3600 and math.floor(age / 60) .. " " .. texts[9] or math.floor(age / 3600) .. " " .. texts[10]) or ""
	place("Src", width - sideWidth, 108 * scale, sideWidth, 12 * scale, 11 * scale, source)
	place("Inv", 0, 108 * scale, sideWidth, 12 * scale, 11 * scale, inventory > 0 and texts[8] .. " " .. TradeValues.format(inventory) or "")
	panel.Visible = true
end

function TradeValues.scanTrade(state)
	local screen, container, trade = TradeValues.tradeGui(state)
	if not screen or not state.settings.value then
		TradeValues.clear(state, "trade")
		TradeValues.clear(state, "tradeInventory")
		return
	end
	TradeValues.load(state, false)
	if state.status ~= "ok" then return end
	local yours, theirs = trade:FindFirstChild("YourOffer"), trade:FindFirstChild("TheirOffer")
	local give, knownGive, countGive = TradeValues.offer(state, yours, "trade")
	local get, knownGet, countGet = TradeValues.offer(state, theirs, "trade")
	local kind, difference = TradeValues.verdict(give, get)
	local language = state.context.configuration.ui and state.context.configuration.ui.lang or "en"
	local labels = ({ru = {win = "Р’Р«Р“РћР”РќРћ", loss = "РќР•Р’Р«Р“РћР”РќРћ", even = "РџРћР РћР’РќРЈ"},
		uk = {win = "Р’РР“Р†Р”РќРћ", loss = "РќР•Р’РР“Р†Р”РќРћ", even = "РџРћР Р†Р’РќРЈ"}})[language] or {win = "WIN", loss = "LOSS", even = "FAIR"}
	local verdict = labels[kind] .. (difference and "  " .. difference or "")
	TradeValues.summary(state, yours, give, knownGive, countGive)
	TradeValues.summary(state, theirs, get, knownGet, countGet, screen.Name == "TradeGUI_Phone" and verdict or nil)
	local inventory = 0
	if state.settings.inv ~= false then
		local items = container:FindFirstChild("Items")
		local main = items and items:FindFirstChild("Main")
		if main and TradeValues.visible(main) then inventory = TradeValues.tiles(state, main, "tradeInventory") end
	else TradeValues.clear(state, "tradeInventory") end
	if screen.Name ~= "TradeGUI_Phone" then TradeValues.tradePanel(state, container, give, get, knownGive, countGive, knownGet, countGet, inventory) end
end

function TradeValues.scanInventory(state)
	local inventory, mobile = TradeValues.inventoryGui(state)
	if not inventory or state.settings.inv == false then TradeValues.clear(state, "inventory"); return end
	TradeValues.load(state, false)
	if state.status ~= "ok" then return end
	local main = inventory:FindFirstChild("Main")
	local weapons, pets = main and main:FindFirstChild("Weapons"), main and main:FindFirstChild("Pets")
	local weaponTotal = TradeValues.tiles(state, weapons and weapons:FindFirstChild("Items"), "inventory")
	local petTotal = TradeValues.tiles(state, pets and pets:FindFirstChild("Items"), "inventory")
	local total = weaponTotal + petTotal
	local badge = inventory:FindFirstChild("__PulseInvBadge")
	if mobile or total <= 0 then if badge then badge.Visible = false end; return end
	local env = state.context.environment
	badge = TradeValues.label(state, inventory, "__PulseInvBadge", "inventory")
	badge.AnchorPoint, badge.Position, badge.Size = env.Vector2.new(0, 1), env.UDim2.new(0, 4, 0, -6), env.UDim2.fromOffset(360, 44)
	local language = state.context.configuration.ui and state.context.configuration.ui.lang or "en"
	local labels = ({ru = {"РРќР’Р•РќРўРђР Р¬", "РѕСЂСѓР¶РёРµ", "РїРёС‚РѕРјС†С‹"}, uk = {"Р†РќР’Р•РќРўРђР ", "Р·Р±СЂРѕСЏ", "СѓР»СЋР±Р»РµРЅС†С–"}})[language]
		or {"INVENTORY", "weapons", "pets"}
	badge.Text, badge.TextSize, badge.Visible = " " .. labels[1] .. "  " .. TradeValues.format(total) .. "   ·   " .. labels[2] .. " "
		.. TradeValues.format(weaponTotal) .. "   ·   " .. labels[3] .. " " .. TradeValues.format(petTotal), 15, true
end

function TradeValues.statusText(state)
	local texts = {"Values", "loading", "unavailable", "min", "h", "ago", "items"}
	if state.status ~= "ok" then return texts[1] .. ": " .. (state.status == "fail" and not state.busy and texts[3] or texts[2]) end
	local age = math.max(0, os.time() - state.t)
	local elapsed = age < 3600 and math.floor(age / 60) .. " " .. texts[4] or math.floor(age / 3600) .. " " .. texts[5]
	return string.format("%s: %d %s · %s %s · supremevalues.com", texts[1], state.n, texts[7], elapsed, texts[6])
end

function TradeValues.install(context)
	local configuration, env, section = context.configuration, context.environment, context.section
	configuration.trade = configuration.trade or {}
	local settings = configuration.trade
	if settings.value == nil then settings.value = false end
	local state = {context = context, settings = settings, status = "idle", t = 0, n = 0, busy = false, tries = 0, nextTry = 0, src = "", labels = {}}
	state.valueOf = function(tile, name) return TradeValues.valueOf(state, tile, name) end
	state.byId = function(id)
		local entry = state.mapped and state.mapped.byKey["i:" .. tostring(id)]
		return entry and entry.v or nil
	end
	state.load = function(force) TradeValues.load(state, force) end
	env.getgenv().__pulseSV = state
	section:Header("Trade")
	section:Toggle({Text = "Trade Value Counter", Desc = "Uses the local sv_values.json cache.", Default = settings.value == true, Callback = function(enabled)
		settings.value = enabled == true
		if enabled then TradeValues.load(state, false) else TradeValues.clear(state, "trade") end
	end})
	section:Toggle({Text = "Inventory Values", Default = settings.inv ~= false, Callback = function(enabled)
		settings.inv = enabled == true
		if enabled then TradeValues.load(state, false)
		else TradeValues.clear(state, "inventory"); TradeValues.clear(state, "tradeInventory") end
	end})
	local note = section:Note({Text = "supremevalues.com"})
	local tradeTime, inventoryTime, noteTime, refreshTime = 0, 0, 0, 0
	if context.runService.Heartbeat then context.connect(context.runService.Heartbeat, function(delta)
		tradeTime += delta
		inventoryTime += delta
		noteTime += delta
		refreshTime += delta
		if tradeTime >= 0.3 then tradeTime = 0; pcall(TradeValues.scanTrade, state) end
		if inventoryTime >= 0.6 then inventoryTime = 0; pcall(TradeValues.scanInventory, state) end
		if noteTime >= 2 then
			noteTime = 0
			pcall(function() note:SetDesc(TradeValues.statusText(state)) end)
		end
		if refreshTime >= 300 then
			refreshTime = 0
			if settings.value or settings.inv ~= false then TradeValues.load(state, false) end
		end
	end) end
	if settings.value or settings.inv ~= false then env.task.delay(3, function() if context.isAlive() then TradeValues.load(state, false) end end) end
	return state, function()
		TradeValues.clear(state)
		if env.getgenv().__pulseSV == state then env.getgenv().__pulseSV = nil end
	end
end

local FarmState = {}
local FARM_ROLES = {Zombie = true, Survivor = true, Vampire = true, Hunter = true, Villager = true, Freezer = true, Runner = true}
local FARM_OPTIONS = {"respawnOnFull", "antiFling", "avoidMurder", "autoFling", "killAura", "pickGun", "shootOnFull"}

function FarmState.murderer(context, roles)
	local globals = context.environment.getgenv and context.environment.getgenv()
	local duel = globals and rawget(globals, "__pulseDuel")
	if duel and duel.on and duel.pick then return duel.pick() end
	for _, player in context.players:GetPlayers() do
		local role = roles[player.Name]
		if player == context.player or not role or role.Role ~= "Murderer" or role.Dead == true or role.Killed == true then continue end
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 and character:FindFirstChild("HumanoidRootPart") then return player, character end
	end
	return nil
end

function FarmState.gun(context)
	local character = context.player.Character
	local equipped = character and character:FindFirstChild("Gun")
	if equipped then return equipped end
	local backpack = context.player:FindFirstChild("Backpack")
	return backpack and backpack:FindFirstChild("Gun") or nil
end

function FarmState.create(context)
	local state = {enabled = false, round = false, active = false, session = 0, total = 0, rate = 0,
		respawnOnFull = false, antiFling = false, avoidMurder = false, autoFling = false, killAura = true,
		pickGun = true, shootOnFull = true, collected = {}, full = {}, skipped = {}, containers = {}, containersAt = 0,
		bagItems = {}, bagAt = 0, coinsStarted = 0, knownRound = false, forcedFull = false}
	local environment = context.environment
	pcall(function()
		if not environment.isfile or not environment.readfile or not environment.isfile("PulseFarmMM2_config.json") then return end
		local saved = context.http:JSONDecode(environment.readfile("PulseFarmMM2_config.json"))
		if type(saved) ~= "table" then return end
		for _, key in FARM_OPTIONS do if type(saved[key]) == "boolean" then state[key] = saved[key] end end
		if type(saved.totalCoins) == "number" then state.total = saved.totalCoins end
	end)
	return state
end

function FarmState.save(context, state)
	if type(context.environment.writefile) ~= "function" then return end
	pcall(function()
		local saved = {totalCoins = state.total}
		for _, key in FARM_OPTIONS do saved[key] = state[key] end
		context.environment.writefile("PulseFarmMM2_config.json", context.http:JSONEncode(saved))
	end)
end

function FarmState.roundStart(state, now, coinsStarted)
	state.round, state.skipped = true, {}
	if not coinsStarted then state.collected = {} end
	table.clear(state.full)
	state.forcedFull, state.coinsStarted, state.knownRound = false, coinsStarted and now or 0, true
	if not coinsStarted then state.active = false end
end

function FarmState.roundEnd(state)
	state.round, state.active, state.collected, state.forcedFull, state.coinsStarted = false, false, {}, false, 0
end

function FarmState.coinCollected(state, now, kind, count, maximum)
	if state.coinsStarted == 0 then state.coinsStarted = now end
	if type(kind) == "string" and type(count) == "number" and type(maximum) == "number" then state.full[kind] = count >= maximum end
	local name = type(kind) == "string" and kind or "Coin"
	local previous = state.collected[name] or 0
	if not state.knownRound and state.collected[name] == nil and type(count) == "number" and count > 1 then previous = count - 1 end
	local added = 1
	if type(count) == "number" then
		added = count >= previous and count - previous or count
		state.collected[name] = count
	end
	if added > 0 then state.session, state.total, state.dirty = state.session + added, state.total + added, true end
	return added
end

function FarmState.refreshBag(context, state)
	local gui = context.player:FindFirstChild("PlayerGui")
	local main = gui and gui:FindFirstChild("MainGUI")
	local game = main and main:FindFirstChild("Game")
	state.bag, state.bagItems = game and game:FindFirstChild("CoinBags") or nil, {}
	if not state.bag then return end
	for _, item in state.bag:GetDescendants() do
		if item.Name == "Full" and item:IsA("GuiObject") and not item:FindFirstAncestorWhichIsA("LuaSourceContainer") then
			table.insert(state.bagItems, item)
		end
	end
end

function FarmState.isFull(context, state, now)
	if state.forcedFull then return true end
	if state.coinsStarted == 0 then return false end
	local any, all = false, true
	for _, full in state.full do any = true; if not full then all = false end end
	if any and all then return true end
	if now - state.coinsStarted < 2 then return false end
	if not state.bag or not state.bag.Parent or now - state.bagAt > 2 then
		state.bagAt = now
		FarmState.refreshBag(context, state)
	end
	if not state.bag or not state.bag.Visible then return false end
	for _, item in state.bagItems do if item.Parent and item.Visible then return true end end
	return false
end

function FarmState.validCoin(context, state, coin)
	if context.environment.getgenv().__pulseAntiCoin or not coin or not coin.Parent or not coin:IsA("BasePart") then return false end
	if not coin:FindFirstChild("TouchInterest") or coin:GetAttribute("Collected") or state.skipped[coin] then return false end
	local id = coin:GetAttribute("CoinID")
	if id ~= nil and state.full[id] then return false end
	return true
end

function FarmState.containers(context, state, now)
	if now - state.containersAt < 0.5 then return state.containers end
	state.containersAt = now
	local containers, seen = {}, {}
	for _, object in context.workspace:GetChildren() do
		local container = object:FindFirstChild("CoinContainer")
		if container and not seen[container] then seen[container] = true; table.insert(containers, container) end
	end
	for _, coin in context.collection:GetTagged("ServerCoinPart") do
		local container = coin.Parent
		if container and not seen[container] and container ~= context.workspace and container:IsDescendantOf(context.workspace) then
			seen[container] = true
			table.insert(containers, container)
		end
	end
	state.containers = containers
	return containers
end

function FarmState.canFarm(context, state, roles)
	if context.environment.getgenv().__pulseRoleFarmHold or type(roles) ~= "table" then return false end
	local role = roles[context.player.Name]
	if not role or not role.Role then return false end
	if role.Dead ~= true and role.Killed ~= true then return true end
	local character = context.player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return FARM_ROLES[tostring(role.Role)] == true and humanoid ~= nil and humanoid.Health > 0
end

local FarmMotion = {}

function FarmMotion.create()
	return {phase = "idle", gotT = 0, learn = {}, tries = 0, got = 0, fails = 0, info = {}, skip = {}, pending = {},
		att = {}, gapT = 4.5, tp = {}, containerAt = 0, containers = {}, filterAt = 0}
end

function FarmMotion.parts(character)
	local parts = {}
	if not character then return parts end
	local head = character:FindFirstChild("Head")
	if head then table.insert(parts, head) end
	for _, child in character:GetChildren() do
		if not child:IsA("Accessory") then continue end
		local handle = child:FindFirstChild("Handle")
		if handle then table.insert(parts, handle) end
	end
	for _, name in {"UpperTorso", "Torso", "HumanoidRootPart", "LowerTorso"} do
		local part = character:FindFirstChild(name)
		if part then table.insert(parts, part) end
	end
	return parts
end

function FarmMotion.touch(context, character, coin)
	local environment = context.environment
	if type(environment.firetouchinterest) ~= "function" or not character or not coin or not coin.Parent then return end
	local globals = environment.getgenv()
	if globals.__pulseInvis and globals.__pulseInvis.active then globals.__pulseInvisPause = environment.os.clock() + 0.35 end
	for _, part in FarmMotion.parts(character) do
		pcall(function() environment.firetouchinterest(part, coin, 0); environment.firetouchinterest(part, coin, 1) end)
	end
end

function FarmMotion.containers(context, state, motion, now)
	if now - motion.containerAt > 1 then
		motion.containerAt = now
		motion.containers = FarmState.containers(context, state, now)
	end
	return motion.containers
end

function FarmMotion.rayParams(context, state, motion, now)
	if not motion.rayParams then
		motion.rayParams = context.environment.RaycastParams.new()
		motion.rayParams.FilterType = context.environment.Enum.RaycastFilterType.Exclude
		pcall(function() motion.rayParams.RespectCanCollide = true end)
	end
	if now - motion.filterAt > 1 then
		motion.filterAt = now
		local ignored = {}
		for _, player in context.players:GetPlayers() do if player.Character then table.insert(ignored, player.Character) end end
		for _, container in FarmMotion.containers(context, state, motion, now) do table.insert(ignored, container) end
		motion.rayParams.FilterDescendantsInstances = ignored
	end
	return motion.rayParams
end

function FarmMotion.floor(context, state, motion, position, offset, depth, now)
	local vector = context.environment.Vector3
	local hit = context.workspace:Raycast(position + vector.new(0, offset or 0.5, 0), vector.new(0, -(depth or 50), 0),
		FarmMotion.rayParams(context, state, motion, now))
	return hit and hit.Position.Y or nil
end

function FarmMotion.coinInfo(context, state, motion, coin, now)
	if motion.info[coin] then return motion.info[coin] end
	local position = coin.Position
	local surface = FarmMotion.floor(context, state, motion, position, 0.5, 40, now) or position.Y - 3
	local hide = context.environment.Vector3.new(position.X, surface - 3.8, position.Z)
	local info = {surf = surface, hide = hide, exposed = FarmMotion.floor(context, state, motion, hide, 0, 7, now) ~= nil}
	motion.info[coin] = info
	return info
end

function FarmMotion.murderPenalty(state, position, murderer)
	if not murderer then return 0 end
	local distance = (position - murderer).Magnitude
	if distance < 24 then return state.avoidMurder and 1000000 or 300 end
	if distance < 48 then return (48 - distance) * 2 end
	return 0
end

function FarmMotion.choose(context, state, motion, position, murderer, now)
	local chosen, lowest
	for _, container in FarmMotion.containers(context, state, motion, now) do
		if not container.Parent then continue end
		for _, coin in container:GetChildren() do
			if not FarmState.validCoin(context, state, coin) or (motion.skip[coin] or 0) >= now or motion.pending[coin] then continue end
			local info = FarmMotion.coinInfo(context, state, motion, coin, now)
			local score = (info.hide - position).Magnitude + math.max(0, coin.Position.Y - info.hide.Y) * 1.2
			if info.exposed then score += 25 end
			score += FarmMotion.murderPenalty(state, coin.Position, murderer)
			if not lowest or score < lowest then chosen, lowest = coin, score end
		end
	end
	if chosen and state.avoidMurder and lowest >= 1000000 then return nil end
	return chosen, lowest
end

function FarmMotion.jump(context, motion, root, destination, forced, now)
	if not forced and (destination - root.Position).Magnitude <= 1000 then return false end
	root.CFrame = context.environment.CFrame.new(destination)
	root.AssemblyLinearVelocity, root.AssemblyAngularVelocity = context.environment.Vector3.zero, context.environment.Vector3.zero
	motion.goT, motion.jumps = now, (motion.jumps or 0) + 1
	return true
end

function FarmMotion.hideAt(context, state, motion, root, now)
	local floor = FarmMotion.floor(context, state, motion, root.Position, 9, 30, now)
	if not floor then return root.Position end
	local position = root.Position
	return context.environment.Vector3.new(position.X, math.min(position.Y, floor - 3.8), position.Z)
end

function FarmMotion.canShootAt(context, position, root)
	local environment, workspace = context.environment, context.workspace
	local character = root.Parent
	local head = character and character:FindFirstChild("Head")
	if not head then return true end
	local attachment = root:FindFirstChild("GunRaycastAttachment")
	local ray = environment.RaycastParams.new()
	ray.FilterType, ray.FilterDescendantsInstances = environment.Enum.RaycastFilterType.Exclude, {character}
	if not attachment then
		local overlap = environment.OverlapParams.new()
		overlap.FilterType, overlap.FilterDescendantsInstances = environment.Enum.RaycastFilterType.Exclude, {character}
		return #workspace:GetPartBoundsInBox(environment.CFrame.new(position + environment.Vector3.new(0, 1, 0)),
			environment.Vector3.new(5, 4.5, 5), overlap) == 0
	end
	local vector, frame = environment.Vector3, environment.CFrame
	local headLocal, muzzle = root.CFrame:PointToObjectSpace(head.Position), attachment.CFrame
	local offsets = {vector.zero, vector.new(0.2, 0, 0), vector.new(-0.2, 0, 0), vector.new(0, 0.2, 0), vector.new(0, -0.2, 0)}
	local function clear(pose)
		local endpoint = (pose * muzzle).Position
		for _, offset in offsets do
			local origin = pose * (headLocal + offset)
			local direction = endpoint - origin
			if direction.Magnitude > 0.001 and workspace:Raycast(origin, direction * ((direction.Magnitude + 0.6) / direction.Magnitude), ray) then return false end
		end
		return true
	end
	for index = 0, 7 do
		local pose = frame.new(position) * frame.Angles(0, index * math.pi / 4, 0)
		if clear(pose) and clear(pose * frame.Angles(0, math.rad(25), 0)) and clear(pose * frame.Angles(0, -math.rad(25), 0)) then return true end
	end
	return false
end

function FarmMotion.findShootSpot(context, root, position, startDepth)
	local vector = context.environment.Vector3
	local minimum = context.workspace.FallenPartsDestroyHeight + 25
	local depth = startDepth or 0
	for offset = depth, depth + 48, 2 do
		local candidate = position - vector.new(0, offset, 0)
		if candidate.Y < minimum then break end
		if FarmMotion.canShootAt(context, candidate, root) then return candidate, offset end
	end
	return position - vector.new(0, depth, 0), depth
end

function FarmMotion.shootSpot(context, state, motion, root, now)
	local spot = motion.spot
	local vector = context.environment.Vector3
	if not spot or vector.new(spot.X - root.Position.X, 0, spot.Z - root.Position.Z).Magnitude > 10 then
		motion.spotBase = FarmMotion.hideAt(context, state, motion, root, now)
		motion.spot, motion.spotD = FarmMotion.findShootSpot(context, root, motion.spotBase, 0)
		motion.spotT = now
		return motion.spot
	end
	if (spot - root.Position).Magnitude < 1 and now - (motion.spotT or 0) > 1 then
		local guard = rawget(context.environment.getgenv(), "__pulseMuzzle")
		if type(guard) == "table" and guard.at and now - guard.at < 0.2 and guard.blocked then
			motion.spot, motion.spotD = FarmMotion.findShootSpot(context, root, motion.spotBase or spot, (motion.spotD or 0) + 2)
		end
		motion.spotT = now
	end
	return motion.spot
end

function FarmMotion.skip(context, state, coin)
	state.skipped[coin] = true
	context.environment.task.delay(30, function() state.skipped[coin] = nil end)
end

function FarmMotion.underMap(context, state, motion, options)
	local now, root, velocity, gyro, character = options.time, options.root, options.velocity, options.gyro, options.character
	local murderer, gun = options.murderer, options.gun
	local speed = math.clamp(tonumber(context.configuration.farm.speed) or 21, 8, 22)
	local coin = motion.coin
	if gun then coin = gun end
	if not gun then
		if coin and not FarmState.validCoin(context, state, coin) then
			if motion.phase == "rise" and motion.riseFrom then
				table.insert(motion.learn, coin.Position.Y - root.Position.Y)
				if #motion.learn > 60 then table.remove(motion.learn, 1) end
			end
			motion.got, motion.coin, motion.phase, coin = motion.got + 1, nil, "go", nil
		end
		if not coin or motion.phase == "go" and now - (motion.pickT or 0) > 0.3 then
			motion.pickT = now
			local candidate, score = FarmMotion.choose(context, state, motion, root.Position, murderer, now)
			if candidate and candidate ~= coin then
				local current
				if coin and FarmState.validCoin(context, state, coin) then
					local info = FarmMotion.coinInfo(context, state, motion, coin, now)
					current = (info.hide - root.Position).Magnitude + math.max(0, coin.Position.Y - info.hide.Y) * 1.2
						+ (info.exposed and 25 or 0) + FarmMotion.murderPenalty(state, coin.Position, murderer)
				end
				if not current or score + 6 < current then
					motion.coin, motion.phase, motion.goT, motion.tries, coin = candidate, "go", now, motion.tries + 1, candidate
				end
			end
		end
	end
	if not coin then
		FarmMotion.move(context, root, velocity, gyro, FarmMotion.hideAt(context, state, motion, root, now), options.delta, speed)
		motion.phase = "wait"
		return
	end
	local info = FarmMotion.coinInfo(context, state, motion, coin, now)
	if motion.phase ~= "rise" then
		if motion.phase ~= "go" then motion.phase, motion.goT = "go", now end
		local force = state.firstJump and coin ~= gun
		if force then state.firstJump = false end
		FarmMotion.jump(context, motion, root, info.hide, force, now)
		local distance = FarmMotion.move(context, root, velocity, gyro, info.hide, options.delta, speed)
		if distance < 0.7 then motion.phase, motion.riseFrom, motion.dwellFrom = "rise", now, nil; return end
		if now - (motion.goT or now) > distance / math.max(speed, 1) + 4 then
			FarmMotion.skip(context, state, coin)
			motion.coin, motion.gunTarget, motion.fails, motion.phase = nil, nil, motion.fails + 1, "go"
		end
		return
	end
	if murderer and coin ~= gun then
		local distance = context.environment.Vector3.new(coin.Position.X - murderer.X, 0, coin.Position.Z - murderer.Z).Magnitude
		if distance < 12 then motion.skip[coin], motion.coin, motion.phase = now + 3, nil, "go"; return end
	end
	local attempts = motion.att[coin] or 0
	local gap = math.max(0.6, motion.gapT - 0.45 * attempts)
	local destination = context.environment.Vector3.new(info.hide.X, math.max(coin.Position.Y - gap, info.hide.Y), info.hide.Z)
	local distance = FarmMotion.move(context, root, velocity, gyro, destination, options.delta, speed)
	if now - (motion.touchAt or 0) >= 1 / 30 then motion.touchAt = now; FarmMotion.touch(context, character, coin) end
	if distance < 0.3 then
		motion.dwellFrom = motion.dwellFrom or now
		if now - motion.dwellFrom >= 0.1 + (coin == gun and 0.25 or 0) then
			motion.att[coin] = attempts + 1
			if attempts + 1 >= 4 then FarmMotion.skip(context, state, coin); motion.fails += 1 end
			if attempts + 1 < 4 then motion.pending[coin] = {t = now + 0.9, gap = gap} end
			if coin == gun then motion.gunTarget = nil end
			motion.coin, motion.dwellFrom, motion.phase = nil, nil, "go"
			return
		end
	end
	if now - (motion.riseFrom or now) > 1.4 then
		FarmMotion.skip(context, state, coin)
		if coin == gun then motion.gunTarget = nil end
		motion.coin, motion.fails, motion.phase = nil, motion.fails + 1, "go"
	end
end

function FarmMotion.fast(context, state, motion, options)
	local now, root, velocity, gyro, character = options.time, options.root, options.velocity, options.gyro, options.character
	local gun, murderer = options.gun, options.murderer
	local speed = math.clamp(tonumber(context.configuration.farm.fastSpeed) or 24, 8, 24)
	local coin = motion.coin
	if coin and coin ~= gun and (not FarmState.validCoin(context, state, coin) or motion.pending[coin]) then
		if not FarmState.validCoin(context, state, coin) then motion.got += 1 end
		motion.coin, coin = nil, nil
	end
	local target = gun
	if not target then
		if not coin or now - (motion.pickT or 0) > 0.3 then
			motion.pickT = now
			local best, lowest
			for _, container in FarmMotion.containers(context, state, motion, now) do
				if not container.Parent then continue end
				for _, candidate in container:GetChildren() do
					if not FarmState.validCoin(context, state, candidate) or (motion.skip[candidate] or 0) >= now or motion.pending[candidate] then continue end
					local score = (candidate.Position - root.Position).Magnitude + FarmMotion.murderPenalty(state, candidate.Position, murderer)
					if not lowest or score < lowest then best, lowest = candidate, score end
				end
			end
			if best and state.avoidMurder and lowest >= 1000000 then best = nil end
			if best and best ~= coin and (not coin or lowest + 6 < (coin.Position - root.Position).Magnitude + FarmMotion.murderPenalty(state, coin.Position, murderer)) then
				motion.coin, motion.goT, motion.tries, coin = best, now, motion.tries + 1, best
			end
		end
		target = coin
	end
	if not target then velocity.Velocity, motion.phase = context.environment.Vector3.zero, "wait"; return end
	motion.phase = "go"
	local force = state.firstJump and target ~= gun
	if force then state.firstJump = false end
	FarmMotion.jump(context, motion, root, target.Position, force, now)
	local distance = FarmMotion.move(context, root, velocity, gyro, target.Position, options.delta, speed)
	if distance < 4 then FarmMotion.touch(context, character, target) end
	if distance < 1 then
		motion.dwellFrom = motion.dwellFrom or now
		if now - motion.dwellFrom >= (target == gun and 0.25 or 0.05) then
			if target == gun then motion.gunTarget = nil end
			if target ~= gun then motion.pending[target] = {t = now + 0.9} end
			motion.coin, motion.dwellFrom = nil, nil
		end
		return
	end
	motion.dwellFrom = nil
	if now - (motion.goT or now) > distance / speed + 4 then
		FarmMotion.skip(context, state, target)
		if target == gun then motion.gunTarget = nil end
		motion.coin, motion.fails = nil, motion.fails + 1
	end
end

function FarmMotion.setTouch(context, state, motion, target, now)
	local teleport = motion.tp
	teleport.ct = teleport.ct or {}
	for coin in teleport.ct do
		if coin ~= target and coin.Parent then continue end
		if coin.Parent then pcall(function() coin.CanTouch = true end) end
		teleport.ct[coin] = nil
	end
	for _, container in FarmMotion.containers(context, state, motion, now) do
		if not container.Parent then continue end
		for _, coin in container:GetChildren() do
			if coin == target or teleport.ct[coin] or not coin:IsA("BasePart") or not coin.CanTouch or not coin:FindFirstChild("TouchInterest") then continue end
			teleport.ct[coin] = true
			pcall(function() coin.CanTouch = false end)
		end
	end
end

function FarmMotion.restoreTouch(motion)
	local teleport = motion.tp
	if not teleport or not teleport.ct then return end
	for coin in teleport.ct do
		if coin.Parent and not coin:GetAttribute("Collected") then pcall(function() coin.CanTouch = true end) end
	end
	teleport.ct = nil
end

function FarmMotion.teleportPick(context, state, motion, now, murderer, previous, current)
	local coins, teleport = {}, motion.tp
	for _, container in FarmMotion.containers(context, state, motion, now) do
		if not container.Parent then continue end
		for _, coin in container:GetChildren() do
			if not FarmState.validCoin(context, state, coin) or (motion.skip[coin] or 0) >= now then continue end
			table.insert(coins, coin)
			teleport.valid = teleport.valid or setmetatable({}, {__mode = "k"})
			teleport.valid[coin] = true
		end
	end
	if #coins == 0 then return nil end
	if previous and (coins[1].Position - previous).Magnitude > 1000 then previous = nil end
	local best, lowest, currentScore
	for _, coin in coins do
		local nearest, second, third = math.huge, math.huge, math.huge
		for _, other in coins do
			if other == coin then continue end
			local distance = (other.Position - coin.Position).Magnitude
			if distance < nearest then nearest, second, third = distance, nearest, second; continue end
			if distance < second then second, third = distance, second; continue end
			if distance < third then third = distance end
		end
		local score = previous and ((coin.Position - previous).Magnitude + 0.25 * (math.min(nearest, 120) + math.min(second, 120)))
			or math.min(nearest, 300) + math.min(second, 300) + math.min(third, 300)
		score += FarmMotion.murderPenalty(state, coin.Position, murderer)
		if coin == current then currentScore = score end
		if not lowest or score < lowest then best, lowest = coin, score end
	end
	if best and state.avoidMurder and lowest >= 1000000 then return nil end
	return best, lowest, currentScore
end

function FarmMotion.home(context, motion, now)
	if motion.homeCF and now - (motion.homeAt or 0) < 5 then return motion.homeCF end
	motion.homeAt, motion.homeCF = now, nil
	local lobby = context.workspace:FindFirstChild("Lobby")
	local spawns = lobby and lobby:FindFirstChild("Spawns")
	if not spawns then return nil end
	local total, count = context.environment.Vector3.zero, 0
	for _, part in spawns:GetDescendants() do
		if part:IsA("BasePart") then total, count = total + part.Position, count + 1 end
	end
	if count > 0 then motion.homeCF = context.environment.CFrame.new(total / count + context.environment.Vector3.new(0, 4, 0)) end
	return motion.homeCF
end

function FarmMotion.teleportReference(context, state, motion, root, now, tickTime)
	local teleport = motion.tp
	if teleport.lastAt == nil then
		teleport.lastAt = motion.evAt or 0
		if motion.evAt and now - motion.evAt < 20 then teleport.lastPos = motion.evPos end
		teleport.seenEv = motion.evAt or 0
		if not motion.evAt and state.coinsStarted > 0 and tickTime - state.coinsStarted > 5 then teleport.cold = now + 2.5 end
	end
	local event = motion.evAt
	if not event or event <= (teleport.seenEv or 0) then return end
	teleport.seenEv = event
	if event <= teleport.lastAt then return end
	teleport.lastAt = event
	if teleport.touchC and event - (teleport.touchT or 0) < 1.5 then teleport.lastPos = teleport.touchC.Position; return end
	local position, nearest, selected = root and root.Position, nil, nil
	for coin in teleport.valid or {} do
		if not coin.Parent or not coin:GetAttribute("Collected") or not position then continue end
		local distance = (coin.Position - position).Magnitude
		if distance < 14 and (not nearest or distance < nearest) then nearest, selected = distance, coin end
	end
	if selected then teleport.lastPos = selected.Position; return end
	teleport.lastPos, teleport.cold = nil, event + 3
end

function FarmMotion.teleport(context, state, motion, options)
	local now, root, velocity, character, gun = options.time, options.root, options.velocity, options.character, options.gun
	local teleport = motion.tp
	local home = FarmMotion.home(context, motion, now) or teleport.start
	teleport.start = teleport.start or root.CFrame
	velocity.Velocity = context.environment.Vector3.zero
	FarmMotion.teleportReference(context, state, motion, root, now, options.tickTime)
	local function returnHome(phase, force)
		motion.phase = phase
		if home and (force or (root.Position - home.Position).Magnitude > 6) then root.CFrame = home end
		root.AssemblyLinearVelocity = context.environment.Vector3.zero
	end
	if teleport.cold and not gun and now < teleport.cold then returnHome("wait"); return end
	local coin = teleport.coin
	if coin then
		local isGun = coin == gun
		local collected = isGun and (coin.Parent == nil or options.hasGun) or not isGun and not FarmState.validCoin(context, state, coin)
		local done = false
		if collected then
			if isGun then motion.gunTarget = nil end
			if not isGun and coin:GetAttribute("Collected") then motion.got += 1 end
			if not isGun and teleport.touching then
				if now > teleport.lastAt then teleport.lastAt = now end
				teleport.lastPos = coin.Position
				local latency = now - (teleport.at or now)
				if latency > 0 and latency < 0.6 then motion.tpLat = math.clamp((motion.tpLat or 0.1) * 0.8 + latency * 0.2, 0.03, 0.3) end
			end
			done = true
		end
		if not collected then
			if teleport.touching and now - teleport.at > 0.9 then
				FarmMotion.skip(context, state, coin)
				motion.fails += 1
				if isGun then motion.gunTarget = nil end
				done = true
			end
			if gun and not isGun then done = true end
		end
		if done then teleport.coin, teleport.touching = nil, false; returnHome("home", true); return end
	end
	if options.full and not gun then returnHome("full"); return end
	if not teleport.coin then
		local target = gun or FarmMotion.teleportPick(context, state, motion, now, options.murderer, teleport.lastPos)
		if not target then returnHome("home"); return end
		teleport.coin, teleport.touching, teleport.at = target, false, now
		teleport.hide = target == gun and target.Position or FarmMotion.coinInfo(context, state, motion, target, now).hide
		motion.tries += 1
		FarmMotion.setTouch(context, state, motion, target, now)
		teleport.ctAt = now
	end
	coin = teleport.coin
	if now - (teleport.ctAt or 0) > 0.1 then
		teleport.ctAt = now
		FarmMotion.setTouch(context, state, motion, coin, now)
	end
	local isGun = coin == gun
	if not isGun and not teleport.touching and now - (teleport.rpAt or 0) > 0.2 then
		teleport.rpAt = now
		local target, score, currentScore = FarmMotion.teleportPick(context, state, motion, now, options.murderer, teleport.lastPos, coin)
		if target and target ~= coin and (not currentScore or score + 2 < currentScore) then
			coin, teleport.coin, teleport.at = target, target, now
			teleport.hide = FarmMotion.coinInfo(context, state, motion, target, now).hide
			FarmMotion.setTouch(context, state, motion, target, now)
			teleport.ctAt = now
		end
	end
	local arrival = now
	if not isGun and teleport.lastPos and (coin.Position - teleport.lastPos).Magnitude < 1000 then
		local speed = math.clamp(tonumber(context.configuration.farm.tpSpeed) or 25, 10, 26)
		arrival = math.max(teleport.lastAt, teleport.lastAt + (coin.Position - teleport.lastPos).Magnitude / speed - 0.4 * (motion.tpLat or 0.1))
	end
	if not teleport.touching and now < arrival - 0.35 then returnHome("wait"); return end
	root.CFrame = context.environment.CFrame.new(teleport.hide)
	root.AssemblyLinearVelocity = context.environment.Vector3.zero
	if teleport.touching or now >= arrival then
		if not teleport.touching then teleport.touching, teleport.at = true, now end
		teleport.touchC, teleport.touchT = coin, now
		FarmMotion.touch(context, character, coin)
		motion.phase = "tp"
		return
	end
	motion.phase = "wait"
end

function FarmMotion.ensureMover(context, root, humanoid, withoutGyro)
	local environment = context.environment
	local velocity = root:FindFirstChild("PulseFarmBV")
	if not velocity then
		velocity = environment.Instance.new("BodyVelocity")
		velocity.Name, velocity.MaxForce, velocity.P = "PulseFarmBV", environment.Vector3.new(9e9, 9e9, 9e9), 30000
		velocity.Velocity = environment.Vector3.zero
		velocity:SetAttribute("PulseMine", true)
		velocity.Parent = root
	end
	local gyro = root:FindFirstChild("PulseFarmBG")
	if withoutGyro and gyro then pcall(function() gyro:Destroy() end); gyro = nil end
	if not withoutGyro and not gyro then
		gyro = environment.Instance.new("BodyGyro")
		gyro.Name, gyro.MaxTorque, gyro.P = "PulseFarmBG", environment.Vector3.new(9e9, 9e9, 9e9), 30000
		gyro:SetAttribute("PulseMine", true)
		gyro.CFrame = environment.CFrame.lookAt(root.Position, root.Position + environment.Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z + 1e-4))
		gyro.Parent = root
	end
	if humanoid and not humanoid.PlatformStand then pcall(function() humanoid.PlatformStand = true end) end
	return velocity, gyro
end

function FarmMotion.move(context, root, velocity, gyro, destination, delta, speed)
	local direction = destination - root.Position
	local distance = direction.Magnitude
	velocity.Velocity = distance < 0.05 and context.environment.Vector3.zero or direction.Unit * math.min(speed, distance / math.max(delta, 1 / 60))
	local horizontal = context.environment.Vector3.new(direction.X, 0, direction.Z)
	if gyro and horizontal.Magnitude > 0.4 then gyro.CFrame = context.environment.CFrame.lookAt(root.Position, root.Position + horizontal.Unit) end
	return distance
end

function FarmMotion.reset(context, motion, character)
	pcall(function()
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if root then
			for _, name in {"PulseFarmBV", "PulseFarmBG"} do local object = root:FindFirstChild(name); if object then object:Destroy() end end
		end
		if humanoid and humanoid.PlatformStand then
			humanoid.PlatformStand = false
			if humanoid.Health > 0 then humanoid:ChangeState(context.environment.Enum.HumanoidStateType.GettingUp) end
		end
	end)
	if motion.ctRestore then pcall(motion.ctRestore) end
	motion.phase, motion.coin, motion.hold = "idle", nil, nil
end

function FarmMotion.updatePending(context, state, motion, now)
	for coin, entry in motion.pending do
		if type(entry) ~= "table" then continue end
		if FarmState.validCoin(context, state, coin) then
			if now > entry.t then
				motion.pending[coin] = nil
				motion.gapT, motion.miss = math.max(1, motion.gapT - 0.25), (motion.miss or 0) + 1
			end
			continue
		end
		motion.pending[coin] = nil
		motion.gapT, motion.ok = math.min(6, motion.gapT + 0.08), (motion.ok or 0) + 1
	end
end

local FarmRuntime = {}

FarmRuntime.MapFarm = {}

function FarmRuntime.MapFarm.create(context)
	local environment = context.environment
	local farm = {file = "PulseHub/mm2_mapfarm.json", data = {}, dirty = false, K = 1.3, first = setmetatable({}, {__mode = "k"})}
	farm.SEED = {house2 = 20.1, hospital3 = 21.7, office3 = 23.4, mansion2 = 24.7, hotel2 = 24.8, bank2 = 25,
		policestation = 25.2, factory = 26.5, biolab = 27, manor = 27.4, barn = 29.2, researchfacility = 29.9,
		vampirescastle = 30.2, farmhouse = 30.9, spaceship = 31.9, mineshaft = 34.7, workplace = 39, milbase = 41.8}
	pcall(function()
		if type(environment.isfile) ~= "function" or not environment.isfile(farm.file) then return end
		local data = context.http:JSONDecode(environment.readfile(farm.file))
		if type(data) == "table" then farm.data = data end
	end)
	farm.alias = type(farm.data.__alias) == "table" and farm.data.__alias or {}
	farm.data.__alias = farm.alias
	if farm.alias.hotel == nil then farm.alias.hotel = "hotel2" end
	if farm.alias.vampirecastle == nil then farm.alias.vampirecastle = "vampirescastle" end
	farm.key = function(name) return (string.lower(tostring(name or "")):gsub("[^%w]", "")) end
	farm.rec = function(key)
		if type(farm.data[key]) ~= "table" then farm.data[key] = {h = 0, d = 0, nn = 0, nnN = 0} end
		return farm.data[key]
	end
	farm.merge = function(key, target)
		farm.alias[key] = target
		local source = farm.data[key]
		if type(source) == "table" then
			local result = farm.rec(target)
			for _, field in {"h", "d", "nn", "nnN"} do result[field] = (tonumber(result[field]) or 0) + (tonumber(source[field]) or 0) end
			farm.data[key] = nil
		end
		farm.dirty = true
	end
	farm.guess = function(key, exists)
		for _, suffix in {"2", "3"} do if exists(key .. suffix) then return key .. suffix end end
		local base = key:match("^(.-)%d+$")
		if base and base ~= "" and exists(base) then return base end
		return nil
	end
	farm.fix = function(exists)
		local merges = {}
		for key, record in farm.data do
			if key == "__alias" or type(record) ~= "table" or exists(key) then continue end
			local target = type(farm.alias[key]) == "string" and farm.alias[key] or farm.guess(key, exists)
			if target then table.insert(merges, {key, target}) end
		end
		for _, pair in merges do farm.merge(pair[1], pair[2]) end
	end
	farm.ckey = function(name, map)
		local key = farm.key(name)
		if type(farm.alias[key]) == "string" then return farm.alias[key] end
		local vote = rawget(environment.getgenv(), "__pulseVoteDbg")
		if not vote or type(vote.isKey) ~= "function" or vote.isKey(key) then return key end
		local guess = farm.guess(key, vote.isKey)
		if guess then farm.merge(key, guess); return guess end
		local win, first = vote.lastWin, map and farm.first[map]
		if not first or type(win) ~= "table" or type(win.k) ~= "string" or not vote.isKey(win.k) then return key end
		local time = tonumber(win.t) or 0
		if first < time - 1 or first - time >= 120 then return key end
		if farm.alias[win.k] ~= nil then return key end
		farm.merge(key, win.k)
		return win.k
	end
	farm.measured = function(key)
		local record = farm.data[key]
		return type(record) == "table" and ((tonumber(record.h) or 0) >= 12 or (tonumber(record.nnN) or 0) >= 3) or false
	end
	farm.map = function()
		for _, map in context.workspace:GetChildren() do
			if not map:IsA("Model") or not map:FindFirstChild("CoinContainer") then continue end
			if not farm.first[map] then farm.first[map] = environment.os.clock() end
			return map
		end
		return nil
	end
	farm.at = function()
		local motion = rawget(environment.getgenv(), "__pulseFarmUF")
		local teleport = motion and motion.tp
		if teleport and teleport.touchC and teleport.touchC.Parent and environment.os.clock() - (teleport.touchT or 0) < 1.5 then
			return teleport.touchC.Position
		end
		local character = context.player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		return root and root.Position or nil
	end
	farm.hop = function()
		local now, map, position = environment.os.clock(), farm.map(), farm.at()
		if position and map and farm.lp and farm.lk == map.Name and now - (farm.lt or 0) < 6 then
			local distance = (position - farm.lp).Magnitude
			if distance < 400 then
				local record = farm.rec(farm.ckey(map.Name, map))
				record.h = (tonumber(record.h) or 0) + 1
				record.d = (tonumber(record.d) or 0) + distance
				if record.h > 400 then record.h, record.d = record.h / 2, record.d / 2 end
				farm.dirty = true
			end
		end
		farm.lp, farm.lt, farm.lk = position, now, map and map.Name or nil
	end
	farm.calib = function()
		local hops, nearest = 0, 0
		for _, record in farm.data do
			if type(record) ~= "table" or (tonumber(record.h) or 0) < 15 or (tonumber(record.nnN) or 0) < 3 then continue end
			hops += record.d / record.h
			nearest += record.nn / record.nnN
		end
		if hops > 0 and nearest > 0 then farm.K = math.clamp(hops / nearest, 0.8, 3) end
	end
	farm.hopOf = function(key)
		local record = farm.data[key]
		if type(record) == "table" then
			if (tonumber(record.h) or 0) >= 12 then return record.d / record.h end
			if (tonumber(record.nnN) or 0) >= 3 then return record.nn / record.nnN * farm.K end
		end
		return farm.SEED[key]
	end
	farm.save = function()
		if not farm.dirty or type(environment.writefile) ~= "function" then return end
		farm.dirty = false
		pcall(function()
			if type(environment.isfolder) == "function" and not environment.isfolder("PulseHub") and type(environment.makefolder) == "function" then
				environment.makefolder("PulseHub")
			end
			environment.writefile(farm.file, context.http:JSONEncode(farm.data))
		end)
	end
	return farm
end

function FarmRuntime.MapFarm.sample(farm)
	local map = farm.map()
	local container = map and map:FindFirstChild("CoinContainer")
	if not container then return end
	local positions = {}
	for _, coin in container:GetChildren() do
		if coin:IsA("BasePart") and coin:FindFirstChild("TouchInterest") and not coin:GetAttribute("Collected") then
			table.insert(positions, coin.Position)
		end
	end
	if #positions < 8 then return end
	local total = 0
	for index, position in positions do
		local nearest = math.huge
		for other, target in positions do
			if index ~= other then nearest = math.min(nearest, (position - target).Magnitude) end
		end
		total += math.min(nearest, 300)
	end
	local record = farm.rec(farm.ckey(map.Name, map))
	record.nn = (tonumber(record.nn) or 0) + total / #positions
	record.nnN = (tonumber(record.nnN) or 0) + 1
	if record.nnN > 200 then record.nn, record.nnN = record.nn / 2, record.nnN / 2 end
	farm.dirty = true
end

function FarmRuntime.MapFarm.install(context, active)
	local farm, environment = FarmRuntime.MapFarm.create(context), context.environment
	environment.getgenv().__pulseMapFarm = farm
	environment.task.spawn(function()
		local saved = environment.os.clock()
		while active() do
			environment.task.wait(3)
			pcall(FarmRuntime.MapFarm.sample, farm)
			if environment.os.clock() - saved > 20 then
				saved = environment.os.clock()
				pcall(farm.calib)
				farm.save()
			end
		end
	end)
	return farm
end

function FarmRuntime.zombie(context)
	local duel = rawget(context.environment.getgenv(), "__pulseDuel")
	if type(duel) == "table" and duel.on and duel.mode == "Zombie" then return duel end
	return nil
end

function FarmRuntime.zombieTarget(context, motion, root, duel)
	if not duel or duel.mine ~= "prey" or context.configuration.farm.zShoot == false then return nil end
	local best, bestDistance, current, currentDistance
	for _, player in context.players:GetPlayers() do
		if not duel.isFoe(player) then continue end
		local character = duel.alive(player)
		local target = character and character:FindFirstChild("HumanoidRootPart")
		if not target or target.Position.Y <= context.workspace.FallenPartsDestroyHeight + 30 then continue end
		local distance = (target.Position - root.Position).Magnitude
		if not bestDistance or distance < bestDistance then best, bestDistance = character, distance end
		if character == motion.zCur then current, currentDistance = character, distance end
	end
	if current and best ~= current and currentDistance < bestDistance + 8 then best = current end
	motion.zCur = best
	return best
end

function FarmRuntime.zombieFling(context, state, motion, duel, root, now)
	local environment, globals = context.environment, context.environment.getgenv()
	local fling = rawget(globals, "__pulseFlingPersist")
	if state.flinging or environment.tick() - (state.lastFling or 0) < 1 or type(fling) ~= "function" then return end
	motion.zfs = motion.zfs or {}
	local best, lowest
	for _, player in context.players:GetPlayers() do
		if not duel.isFoe(player) or now < (motion.zfs[player] or 0) then continue end
		local character = duel.alive(player)
		local target = character and character:FindFirstChild("HumanoidRootPart")
		if not target or target.Position.Y <= context.workspace.FallenPartsDestroyHeight + 30 then continue end
		local backpack = player:FindFirstChildOfClass("Backpack")
		local gun = character:FindFirstChild("Gun") or backpack and backpack:FindFirstChild("Gun")
		local score = (target.Position - root.Position).Magnitude + (gun and 0 or 100000)
		if not lowest or score < lowest then best, lowest = player, score end
	end
	if not best then return end
	state.flinging, state.lastFling = true, environment.tick()
	local antiFling = state.antiFling
	state.antiFling = false
	environment.task.spawn(function()
		local ok, result = pcall(fling, best, {time = 12, stop = function()
			local character = context.player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			return not state.enabled or not state.round or not humanoid or humanoid.Health <= 0 or not FarmRuntime.zombie(context)
				or not duel.isFoe(best) or context.configuration.farm.zFling == false
		end})
		state.antiFling, state.flinging, state.lastFling = antiFling, false, environment.tick()
		if not ok or not result then motion.zfs[best] = environment.os.clock() + 6 end
	end)
end

function FarmRuntime.killAll(context)
	local character, environment = context.player.Character, context.environment
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or humanoid.Health <= 0 then return end
	local knife = character:FindFirstChild("Knife")
	if not knife then
		local backpack = context.player:FindFirstChild("Backpack")
		knife = backpack and backpack:FindFirstChild("Knife")
		if knife and knife:IsA("Tool") then knife.Parent = character end
	end
	if not knife then return end
	local handle = knife:FindFirstChild("Handle") or knife:FindFirstChildWhichIsA("BasePart")
	if not handle or not environment.firetouchinterest then return end
	for _, player in context.players:GetPlayers() do
		if player == context.player or not player.Character then continue end
		local target = player.Character
		local targetHumanoid, targetRoot = target:FindFirstChild("Humanoid"), target:FindFirstChild("HumanoidRootPart")
		if not targetHumanoid or targetHumanoid.Health <= 0 or not targetRoot then continue end
		for _, name in {"HumanoidRootPart", "UpperTorso", "Torso", "LowerTorso", "Head"} do
			local part = target:FindFirstChild(name)
			if not part then continue end
			pcall(function()
				environment.firetouchinterest(handle, part, 0)
				environment.firetouchinterest(handle, part, 1)
				environment.firetouchinterest(part, handle, 0)
				environment.firetouchinterest(part, handle, 1)
			end)
		end
		pcall(function() knife:Activate() end)
	end
end

function FarmRuntime.shoot(context, motion, target)
	local character = context.player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not target or not character or not humanoid or humanoid.Health <= 0 then return false end
	if not character:FindFirstChild("Gun") then
		local backpack = context.player:FindFirstChild("Backpack")
		local gun = backpack and backpack:FindFirstChild("Gun")
		if not gun then return false end
		pcall(function() humanoid:EquipTool(gun) end)
		return true
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local gyro = root and root:FindFirstChild("PulseFarmBG")
	if gyro then pcall(function() gyro:Destroy() end) end
	local globals = context.environment.getgenv()
	local aim = rawget(globals, "__pulseAimX")
	if aim and aim.alive and type(aim.fireFor) == "function" then
		if (type(aim.ready) ~= "function" or aim.ready()) and not aim.queued
			and not (aim.pending and not aim.pending.dead and context.environment.os.clock() - (aim.pending.t or 0) < 0.5) then
			local ok, sent = pcall(aim.fireFor, target, true, false)
			if ok and sent then motion.shots, motion.shotAt = (motion.shots or 0) + 1, context.environment.os.clock() end
		end
		return true
	end
	if type(globals.__pulseShotMurder) == "function" then pcall(globals.__pulseShotMurder) end
	return true
end

function FarmRuntime.resetMotion(motion)
	FarmMotion.restoreTouch(motion)
	motion.coin, motion.hold, motion.gunTarget = nil, nil, nil
	motion.info, motion.skip, motion.pending, motion.att, motion.tp = {}, {}, {}, {}, {}
	if motion.phase ~= "idle" then motion.phase = "go" end
end

function FarmRuntime.setEnabled(context, state, motion, enabled)
	state.enabled = enabled
	local globals = context.environment.getgenv()
	local antiCoin = globals.__pulseAntiCoinInfo
	if enabled and globals.__pulseAntiCoin and antiCoin and type(antiCoin.set) == "function" then
		state.restoreAntiCoin = true
		pcall(antiCoin.set, false)
	end
	if not enabled and state.restoreAntiCoin then
		state.restoreAntiCoin = false
		if antiCoin and type(antiCoin.set) == "function" then pcall(antiCoin.set, true) end
	end
	if enabled then state.firstJump = true; return end
	state.active = false
	FarmMotion.reset(context, motion, context.player.Character)
end

function FarmRuntime.installRejoin(context, api)
	local environment, globals = context.environment, context.environment.getgenv()
	local state = {busy = false, tries = 0}
	globals.__pulseRejoin = state
	state.onKick = function(message)
		pcall(function()
			local webhook = rawget(globals, "__pulseFarmWebhook")
			if type(webhook) == "table" and type(webhook.onKick) == "function" then environment.task.spawn(webhook.onKick, message) end
		end)
		if state.busy or context.configuration.farm.rejoin == false or not api.getEnabled() then return end
		local text = tostring(message or ""):lower()
		for _, blocked in {"same account", "another device", "different device", "banned", "anti stealer"} do
			if text:find(blocked, 1, true) then return end
		end
		state.busy, state.msg = true, tostring(message or "")
		environment.task.spawn(function()
			while context.isAlive() do
				state.tries += 1
				pcall(function()
					if state.tries <= 2 then
						context.teleport:TeleportToPlaceInstance(environment.game.PlaceId, environment.game.JobId, context.player)
						return
					end
					context.teleport:Teleport(environment.game.PlaceId, context.player)
				end)
				local wait = state.tries <= 6 and 10 or (state.tries <= 12 and 30 or 60)
				environment.task.wait(wait)
			end
		end)
	end
	if context.guiService.ErrorMessageChanged then
		context.connect(context.guiService.ErrorMessageChanged, function(message)
			if type(message) == "string" and message ~= "" then state.onKick(message) end
		end)
	end
	environment.task.spawn(function()
		local overlay
		pcall(function() overlay = context.coreGui:WaitForChild("RobloxPromptGui", 20):WaitForChild("promptOverlay", 20) end)
		if not overlay or not context.isAlive() then return end
		context.connect(overlay.ChildAdded, function(prompt)
			if prompt.Name ~= "ErrorPrompt" then return end
			environment.task.wait(0.5)
			local message = ""
			pcall(function() message = context.guiService:GetErrorMessage() end)
			if message == "" then
				pcall(function()
					for _, label in prompt:GetDescendants() do
						if label:IsA("TextLabel") and #label.Text > #message then message = label.Text end
					end
				end)
			end
			state.onKick(message ~= "" and message or "disconnected")
		end)
	end)
	return state
end

function FarmRuntime.tick(context, state, motion, runtime, delta)
	local environment, globals = context.environment, context.environment.getgenv()
	local now, tickTime = environment.os.clock(), environment.tick()
	local character = context.player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local alive = humanoid and humanoid.Health > 0
	if now - runtime.roundAt >= 0.5 then
		runtime.roundAt = now
		for _, container in FarmState.containers(context, state, now) do
			if not container.Parent or #container:GetChildren() == 0 then continue end
			if state.coinsStarted == 0 then state.coinsStarted = tickTime end
			if not state.round then state.round, state.firstJump = true, true end
			break
		end
		local ok, roles = pcall(context.roles)
		state.active = state.enabled and alive and ok and FarmState.canFarm(context, state, roles) or false
	end
	if state.enabled and state.round and alive and not state.active and motion.phase ~= "idle" then
		motion.cfLost = motion.cfLost or now
		if now - motion.cfLost < 1.5 then
			if root and humanoid then
				local velocity = FarmMotion.ensureMover(context, root, humanoid, false)
				velocity.Velocity = environment.Vector3.zero
			end
			return
		end
	end
	if not state.enabled or not state.round or not alive or state.active then motion.cfLost = nil end
	if not state.enabled or not state.round or not state.active or not alive or not root or state.flinging then
		if motion.phase ~= "idle" then FarmMotion.reset(context, motion, character) end
		return
	end
	if globals.__pulseManualFling or globals.__pulseTouchFlinging then
		if motion.phase ~= "idle" then FarmMotion.reset(context, motion, character) end
		return
	end
	FarmMotion.updatePending(context, state, motion, now)
	local ok, roles = pcall(context.roles)
	local murderer
	if ok and type(roles) == "table" then
		local _, target = FarmState.murderer(context, roles)
		local targetRoot = target and target:FindFirstChild("HumanoidRootPart")
		murderer = targetRoot and targetRoot.Position
	end
	local full = FarmState.isFull(context, state, tickTime)
	local duel = FarmRuntime.zombie(context)
	local hasGun = FarmState.gun(context) ~= nil
	local zombieTarget = hasGun and not motion.gunTarget and FarmRuntime.zombieTarget(context, motion, root, duel) or nil
	motion.zTarget = zombieTarget
	local handled = false
	if duel and duel.mine == "hunt" then
		handled = true
		if not full then motion.zkN, motion.zkT = nil, nil end
		if full then
			local keepKilling = false
			local killPass = rawget(globals, "__pulseKillPass")
			if context.configuration.farm.zKill ~= false and type(killPass) == "function" and killPass() then
				local count = 0
				for _, player in context.players:GetPlayers() do if duel.isFoe(player) and duel.alive(player) then count += 1 end end
				if count ~= motion.zkN then motion.zkN, motion.zkT = count, now end
				keepKilling = now - (motion.zkT or 0) <= 10
			end
			if not keepKilling and context.configuration.farm.zFling ~= false then FarmRuntime.zombieFling(context, state, motion, duel, root, now) end
		end
	end
	if duel and duel.mine == "prey" and not (state.respawnOnFull and full) then
		handled = true
		if zombieTarget and zombieTarget.Parent and hasGun and now - (motion.shootT or 0) >= 0.15 then
			motion.shootT = now
			pcall(FarmRuntime.shoot, context, motion, zombieTarget)
		end
	end
	if full and not handled then
		local role = ok and type(roles) == "table" and roles[context.player.Name]
		local isMurderer = role and role.Role and tostring(role.Role):lower():find("murder") ~= nil
		if isMurderer and state.killAura then
			pcall(FarmRuntime.killAll, context)
			handled = true
		end
		if not handled and state.shootOnFull and FarmState.gun(context) and murderer then
			local _, target = FarmState.murderer(context, roles)
			if target and now - (motion.shootT or 0) >= 0.2 then motion.shootT = now; pcall(FarmRuntime.shoot, context, motion, target) end
			handled = target ~= nil
		end
		if not handled and state.respawnOnFull and not state.forcedFull and not state.respawnPending and tickTime - (state.lastRespawn or 0) > 3 then
			state.respawnPending = true
			environment.task.delay(0.4, function()
				state.respawnPending = false
				if not FarmState.isFull(context, state, environment.tick()) or state.forcedFull then return end
				local current = context.player.Character
				local currentHumanoid = current and current:FindFirstChildOfClass("Humanoid")
				if not currentHumanoid or currentHumanoid.Health <= 0 then return end
				state.active, currentHumanoid.Health, state.lastRespawn, state.forcedFull = false, 0, environment.tick(), true
				table.clear(state.full)
			end)
		end
	end
	if now - runtime.gunAt >= 0.15 then
		runtime.gunAt = now
		local drop = state.pickGun and context.drops.findDrop() or nil
		local role = ok and type(roles) == "table" and roles[context.player.Name]
		if not drop or FarmState.gun(context) or not role or tostring(role.Role) ~= "Innocent" or role.Dead == true or role.Killed == true then
			motion.gunTarget, motion.gunSince = nil, nil
		end
		if drop and not FarmState.gun(context) and role and tostring(role.Role) == "Innocent" and role.Dead ~= true and role.Killed ~= true then
			if motion.gunSeen ~= drop then motion.gunSeen, motion.gunSince = drop, now end
			FarmMotion.touch(context, character, drop)
			if now - motion.gunSince > 0.8 and motion.gunTarget ~= drop then
				motion.gunTarget, motion.info[drop], motion.phase, motion.goT = drop, nil, "go", now
			end
		end
	end
	local gun = motion.gunTarget
	if gun and (not gun.Parent or not state.pickGun) then motion.gunTarget, gun = nil, nil end
	local method = context.configuration.farm.method
	if method ~= "Teleport" and method ~= "Fast" then method = "Under Map" end
	local aim = zombieTarget and rawget(globals, "__pulseAimX")
	local zombieReady = zombieTarget and type(aim) == "table" and aim.alive and type(aim.ready) == "function" and aim.ready() and now >= (motion.zSkip or 0)
	if zombieReady then
		motion.zSince = motion.zSince or now
		if now - motion.zSince > 3 then motion.zSkip, motion.zSince, zombieReady = now + 2, nil, false end
	end
	if not zombieReady and motion.zSince then
		motion.zSince = nil
		if motion.phase == "zshoot" then motion.phase, motion.goT = "go", now end
	end
	local zombieShooting = zombieReady and method == "Under Map"
	local shooting = full and not gun and state.shootOnFull and hasGun and murderer ~= nil
	local velocity, gyro = FarmMotion.ensureMover(context, root, humanoid, shooting)
	if zombieShooting and gyro then pcall(function() gyro:Destroy() end); gyro = nil end
	if method ~= motion.lastMethod then
		motion.lastMethod, motion.coin, motion.hold, motion.dwellFrom = method, nil, nil, nil
		FarmMotion.restoreTouch(motion)
		motion.tp = {}
	end
	if method == "Teleport" and shooting then
		if (root.Position - murderer).Magnitude > 120 then
			local near = murderer + environment.Vector3.new(14, 0, 0)
			local floor = FarmMotion.floor(context, state, motion, near, 6, 40, now)
			if floor then
				root.CFrame = environment.CFrame.new(environment.Vector3.new(near.X, floor - 3.8, near.Z))
				root.AssemblyLinearVelocity, motion.spot = environment.Vector3.zero, nil
			end
		end
		motion.phase, motion.coin, motion.tp.coin = "full", nil, nil
		FarmMotion.move(context, root, velocity, gyro, FarmMotion.shootSpot(context, state, motion, root, now), delta,
			math.clamp(tonumber(context.configuration.farm.speed) or 21, 8, 22))
		return
	end
	if full and not gun and method ~= "Teleport" then
		motion.phase, motion.coin = "full", nil
		if shooting or zombieTarget then
			FarmMotion.move(context, root, velocity, gyro, FarmMotion.shootSpot(context, state, motion, root, now), delta,
				math.clamp(tonumber(context.configuration.farm.speed) or 21, 8, 22))
			return
		end
		if not motion.hold or (motion.hold - root.Position).Magnitude > 60 then motion.hold = FarmMotion.hideAt(context, state, motion, root, now) end
		FarmMotion.move(context, root, velocity, gyro, motion.hold, delta, math.clamp(tonumber(context.configuration.farm.speed) or 21, 8, 22))
		return
	end
	if zombieShooting then
		motion.phase = "zshoot"
		FarmMotion.move(context, root, velocity, gyro, FarmMotion.shootSpot(context, state, motion, root, now), delta,
			math.clamp(tonumber(context.configuration.farm.speed) or 21, 8, 22))
		return
	end
	motion.hold, motion.spot = nil, nil
	local options = {time = now, tickTime = tickTime, root = root, velocity = velocity, gyro = gyro, character = character,
		delta = delta, gun = gun, murderer = murderer, full = full, hasGun = FarmState.gun(context) ~= nil}
	if method == "Teleport" then state.firstJump = false; FarmMotion.teleport(context, state, motion, options); return end
	if method == "Fast" then FarmMotion.fast(context, state, motion, options); return end
	FarmMotion.underMap(context, state, motion, options)
end

function FarmRuntime.install(context)
	local environment, globals = context.environment, context.environment.getgenv()
	globals.PULSE_FARM_MM2_VERSION = (globals.PULSE_FARM_MM2_VERSION or 0) + 1
	local generation = globals.PULSE_FARM_MM2_VERSION
	globals.PULSE_FARM_MM2_HEARTBEAT = true
	local state, motion = FarmState.create(context), FarmMotion.create()
	motion.ctRestore = function() FarmMotion.restoreTouch(motion) end
	globals.__pulseFarmUF = motion
	local api = {}
	api.setEnabled = function(value) FarmRuntime.setEnabled(context, state, motion, value) end
	api.getEnabled = function() return state.enabled end
	local setters = {Respawn = "respawnOnFull", AntiFling = "antiFling", Avoid = "avoidMurder", AutoFling = "autoFling",
		KillAura = "killAura", PickGun = "pickGun", ShootFull = "shootOnFull"}
	for name, key in setters do
		api["set" .. name] = function(value) state[key] = value; FarmState.save(context, state) end
		api["get" .. name] = function() return state[key] end
	end
	api.getSession = function() return state.session end
	api.getTotal = function() return state.total end
	api.getRate = function() return state.rate end
	api.getStatus = function()
		if not state.round then return "waiting" end
		if not state.active then return "spectating" end
		return FarmState.isFull(context, state, environment.tick()) and "full" or "farming"
	end
	globals.__pulseFarmAPI = api
	FarmRuntime.installRejoin(context, api)
	local function active() return globals.PULSE_FARM_MM2_HEARTBEAT and globals.PULSE_FARM_MM2_VERSION == generation and context.isAlive() end
	local mapFarm = FarmRuntime.MapFarm.install(context, active)
	local runtime = {roundAt = 0, gunAt = 0}
	context.connect(context.runService.Heartbeat, function(delta)
		if not active() then return end
		local ok, message = pcall(FarmRuntime.tick, context, state, motion, runtime, delta)
		if not ok then motion.err = tostring(message); FarmMotion.reset(context, motion, context.player.Character) end
	end)
	context.connect(context.runService.Stepped, function()
		if not active() or motion.phase == "idle" then return end
		local character = context.player.Character
		if not character then return end
		local parts
		if type(globals.__pulseNoclipParts) == "function" then
			local ok, result = pcall(globals.__pulseNoclipParts, character)
			if ok and type(result) == "table" then parts = result end
		end
		if not parts then
			parts = {}
			for _, part in character:GetDescendants() do if part:IsA("BasePart") then table.insert(parts, part) end end
		end
		for _, part in parts do if part.Parent and part.CanCollide then part.CanCollide = false end end
	end)
	environment.task.spawn(function()
		local remotes = context.storage:WaitForChild("Remotes", 20)
		local gameplay = remotes and remotes:WaitForChild("Gameplay", 20)
		if not gameplay or not active() then return end
		local function listen(name, callback)
			local remote = gameplay:FindFirstChild(name)
			if remote then context.connect(remote.OnClientEvent, callback) end
		end
		listen("RoundStart", function()
			FarmState.roundStart(state, environment.tick(), false)
			state.firstJump = true
			FarmRuntime.resetMotion(motion)
		end)
		listen("CoinsStarted", function()
			FarmState.roundStart(state, environment.tick(), true)
			state.firstJump = true
			FarmRuntime.resetMotion(motion)
		end)
		listen("RoundEndFade", function() FarmState.roundEnd(state) end)
		listen("CoinCollected", function(kind, count, maximum)
			if state.enabled then pcall(mapFarm.hop) end
			motion.evAt = environment.os.clock()
			local character = context.player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			motion.evPos = motion.tp.touchC and motion.tp.touchC.Parent and motion.evAt - (motion.tp.touchT or 0) < 1.5
				and motion.tp.touchC.Position or root and root.Position or nil
			FarmState.coinCollected(state, environment.tick(), kind, count, maximum)
		end)
	end)
	environment.task.spawn(function()
		local history, elapsed, last = {}, 0, environment.tick()
		while active() do
			local now = environment.tick()
			if state.enabled then
				elapsed += math.min(now - last, 10)
				table.insert(history, {elapsed, state.session})
				while #history > 2 and elapsed - history[1][1] > 3600 do table.remove(history, 1) end
				local interval = history[#history][1] - history[1][1]
				if interval >= 30 then state.rate = math.max(0, math.floor((history[#history][2] - history[1][2]) / interval * 60 + 0.5)) end
			end
			environment.task.wait(2)
			last = now
		end
	end)
	environment.task.spawn(function()
		while active() do
			environment.task.wait(5)
			if state.dirty then state.dirty = false; FarmState.save(context, state) end
		end
	end)
	local function stop()
		FarmRuntime.setEnabled(context, state, motion, false)
		if globals.PULSE_FARM_MM2_VERSION == generation then globals.PULSE_FARM_MM2_HEARTBEAT = false end
	end
	return state, motion, api, stop
end

FarmRuntime.Webhook = {}
FarmRuntime.Webhook.icons = {coin = "offline://pulsehub.gg/assets/mm2wh/coin.png", candy = "offline://pulsehub.gg/assets/mm2wh/candy.png",
	mm2 = "offline://pulsehub.gg/assets/mm2wh/mm2.png"}
FarmRuntime.Webhook.prestiges = {[0] = "", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"}
FarmRuntime.Webhook.statuses = {waiting = "Waiting", farming = "Farming", spectating = "Spectating", full = "Full bag"}

function FarmRuntime.Webhook.valid(url)
	return type(url) == "string" and (url:match("^offline://[%w%.]*discord%.com/api/webhooks/%d+/[%w%-_]+") ~= nil
		or url:match("^offline://[%w%.]*discordapp%.com/api/webhooks/%d+/[%w%-_]+") ~= nil)
end

function FarmRuntime.Webhook.number(value)
	local number = math.floor(tonumber(value) or 0)
	local text = tostring(math.abs(number)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if text:sub(1, 1) == "," then text = text:sub(2) end
	return (number < 0 and "-" or "") .. text
end

function FarmRuntime.Webhook.duration(value)
	local seconds = math.max(0, math.floor(value))
	local hours, minutes = math.floor(seconds / 3600), math.floor(seconds % 3600 / 60)
	if hours > 0 then return string.format("%dh %02dm", hours, minutes) end
	return string.format("%dm %02ds", minutes, seconds % 60)
end

function FarmRuntime.Webhook.load(context)
	local environment = context.environment
	local settings = {url = "", on = false, every = 10, kick = true}
	pcall(function()
		if not environment.isfile or not environment.isfile("PulseHub/mm2_webhook.json") then return end
		local data = context.http:JSONDecode(environment.readfile("PulseHub/mm2_webhook.json"))
		if type(data) ~= "table" then return end

		if type(data.url) == "string" then settings.url = data.url end
		settings.on = data.on == true
		settings.every = math.clamp(tonumber(data.every) or 10, 1, 60)
		settings.kick = data.kick ~= false
	end)
	return settings
end

function FarmRuntime.Webhook.save(state)
	local environment = state.context.environment
	pcall(function()
		if environment.isfolder and environment.makefolder and not environment.isfolder("PulseHub") then environment.makefolder("PulseHub") end
		environment.writefile("PulseHub/mm2_webhook.json", state.context.http:JSONEncode(state.cfg))
	end)
end

function FarmRuntime.Webhook.profile(state)
	local context, environment = state.context, state.context.environment
	local result = {}
	pcall(function()
		local modules = context.storage:FindFirstChild("Modules")
		local profile = environment.require(modules:FindFirstChild("ProfileData"))
		local levels = environment.require(modules:FindFirstChild("LevelModule"))
		local materials = profile.Materials and profile.Materials.Owned or {}
		result.coins = tonumber(materials.Coins)

		local latest, candy
		for name, value in materials do
			local year = type(name) == "string" and tonumber(name:match("^Candies(%d+)$"))
			if year and tonumber(value) and (not latest or year > latest) then latest, candy = year, name end
		end
		if candy then result.candies = tonumber(materials[candy]) end
		result.level = tonumber(levels.GetLevel(profile.NewXP))
		result.prestige = tonumber(profile.Prestige) or 0
	end)
	return result
end

function FarmRuntime.Webhook.embed(state, kind, reason)
	local context, environment = state.context, state.context.environment
	local api = environment.getgenv().__pulseFarmAPI
	local icons = FarmRuntime.Webhook.icons
	local session = api and api.getSession and api.getSession() or 0
	local rate = api and api.getRate and api.getRate() or 0
	local total = api and api.getTotal and api.getTotal() or 0
	local status = api and api.getStatus and api.getStatus() or "waiting"
	local profile = FarmRuntime.Webhook.profile(state)
	local number = FarmRuntime.Webhook.number
	local fields = {
		{name = "Session", value = "**+" .. number(session) .. "**", inline = true},
		{name = "Per hour", value = "~" .. number(rate * 60), inline = true},
		{name = "Since last report", value = "+" .. number(math.max(session - (state.lastSess or 0), 0)), inline = true},
	}
	if profile.candies ~= nil then table.insert(fields, {name = "Candies", value = number(profile.candies), inline = true}) end
	if profile.coins then table.insert(fields, {name = "Coins", value = number(profile.coins), inline = true}) end
	table.insert(fields, {name = "All-time farmed", value = number(total), inline = true})
	if profile.level then
		local prestige = FarmRuntime.Webhook.prestiges[profile.prestige or 0] or tostring(profile.prestige)
		table.insert(fields, {name = "Level", value = tostring(profile.level) .. (prestige ~= "" and " · " .. prestige or ""), inline = true})
	end
	table.insert(fields, {name = "Status", value = FarmRuntime.Webhook.statuses[status] or tostring(status), inline = true})
	table.insert(fields, {name = "Runtime", value = FarmRuntime.Webhook.duration(environment.os.clock() - state.startAt), inline = true})

	local title = kind == "test" and "Webhook Connected" or "Auto Farm Report"
	local color = profile.candies ~= nil and 16753920 or 16104778
	local description = string.format("**Player** `%s`\n**Server** `%s`", context.player.Name, tostring(environment.game.JobId):sub(1, 8))
	if kind == "kick" then
		title, color = "Disconnected", 15158332
		description ..= "\n**Reason** " .. tostring(reason or "Connection lost"):sub(1, 300)
	end
	return {author = {name = "Murder Mystery 2 | Winter Farm", icon_url = icons.mm2}, title = title, description = description, color = color,
		thumbnail = {url = profile.candies ~= nil and icons.candy or icons.coin}, fields = fields,
		footer = {text = "pulsehub.gg", icon_url = icons.coin}, timestamp = environment.DateTime.now():ToIsoDate()}
end

function FarmRuntime.Webhook.post(state, payload)
	local environment = state.context.environment
	local request = environment.request

	local body = state.context.http:JSONEncode(payload)
	local ok, response = pcall(request, {Url = state.cfg.url, Method = "POST", Headers = {["Content-Type"] = "application/json"}, Body = body})
	if not ok then return false, tostring(response) end

	local status = type(response) == "table" and tonumber(response.StatusCode or response.status) or 0
	return status >= 200 and status < 300, status
end

function FarmRuntime.Webhook.send(state, kind, reason)
	if not FarmRuntime.Webhook.valid(state.cfg.url) then return false, "url" end

	local embed = FarmRuntime.Webhook.embed(state, kind, reason)
	local success, code = FarmRuntime.Webhook.post(state, {username = "Winter Farm", avatar_url = (state.icons or FarmRuntime.Webhook.icons).mm2, embeds = {embed}})
	if success then
		state.sent += 1
		if kind ~= "kick" then
			local api = state.context.environment.getgenv().__pulseFarmAPI
			state.lastSess = api and api.getSession and api.getSession() or state.lastSess
		end
	end
	state.lastCode = code
	return success, code
end

function FarmRuntime.Webhook.onKick(state, reason)
	if not state.cfg.kick or not FarmRuntime.Webhook.valid(state.cfg.url) then return end

	local now = state.context.environment.os.clock()
	if now - state.kickAt < 60 then return end
	state.kickAt = now
	FarmRuntime.Webhook.send(state, "kick", reason)
end

function FarmRuntime.Webhook.step(state)
	if not state.cfg.on or not FarmRuntime.Webhook.valid(state.cfg.url) then return end

	local environment = state.context.environment
	local api = environment.getgenv().__pulseFarmAPI
	local now = environment.os.clock()
	if not (api and api.getEnabled and api.getEnabled()) then state.lastSent = now; return end
	if now - state.lastSent < state.cfg.every * 60 then return end

	state.lastSent = now
	FarmRuntime.Webhook.send(state, "report")
end

function FarmRuntime.Webhook.controls(state)
	local context, settings = state.context, state.cfg
	local section, environment = context.section, context.environment
	section:Header("Webhook")
	section:Input({Text = "Webhook URL", Desc = "Offline mode. External delivery is disabled.", Placeholder = "offline://discord.com/api/webhooks/...", Default = settings.url,
		Callback = function(value)
			settings.url = tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", "")
			FarmRuntime.Webhook.save(state)
		end})
	section:Toggle({Text = "Send Farm Stats", Default = settings.on, NoSave = true, Callback = function(value)
		settings.on = value == true
		if settings.on then state.lastSent = environment.os.clock() end
		FarmRuntime.Webhook.save(state)
	end})
	section:Slider({Text = "Every", Min = 1, Max = 60, Default = settings.every, Decimals = 0, Suffix = " min", NoSave = true, Callback = function(value)
		settings.every = math.clamp(tonumber(value) or 10, 1, 60)
		FarmRuntime.Webhook.save(state)
	end})
	section:Toggle({Text = "Disconnect Alert", Default = settings.kick, NoSave = true, Callback = function(value)
		settings.kick = value == true
		FarmRuntime.Webhook.save(state)
	end})
	section:Button({Text = "Send Test", Callback = function()
		environment.task.spawn(function()
			if not FarmRuntime.Webhook.valid(settings.url) then
				pcall(function() context.window:Notify({Title = ("Invalid webhook URL"), Kind = "error", Duration = 3}) end)
				return
			end
			local ok, code = FarmRuntime.Webhook.send(state, "test")
			pcall(function() context.window:Notify({Title = (ok and "Sent" or "Send failed"), Text = ok and "" or tostring(code),
				Kind = ok and "success" or "error", Duration = 3}) end)
		end)
	end})
end

function FarmRuntime.Webhook.install(context)
	local environment = context.environment
	local now = environment.os.clock()
	local state = {context = context, cfg = FarmRuntime.Webhook.load(context), lastSent = now, lastSess = 0, startAt = now, sent = 0, kickAt = 0}
	state.send = function(kind, reason) return FarmRuntime.Webhook.send(state, kind, reason) end
	state.onKick = function(reason) FarmRuntime.Webhook.onKick(state, reason) end
	environment.getgenv().__pulseFarmWebhook = state
	environment.task.spawn(function()
		while not state.closed and context.isAlive() do
			environment.task.wait(5)
			pcall(FarmRuntime.Webhook.step, state)
		end
	end)
	FarmRuntime.Webhook.controls(state)
	return state, function() state.closed = true end
end

function FarmRuntime.controls(context, api)
	local section, settings, environment = context.section, context.configuration.farm, context.environment
	section:Header("Coin Stats")
	local grid = section:Grid({Columns = 2, Height = 66, MinWidth = 150})
	local cards = {}
	for _, options in {{"Session", "Accent", "timer"}, {"Coins / day", "Warning", "coins"},
		{"Total", "Info", "wallet"}, {"Status", "Success", "activity"}} do
		pcall(function() cards[options[1]] = grid:Card({Name = options[1], Value = "-", Tone = options[2], Icon = options[3]}) end)
	end
	section:Header("Coin Farm")
	section:Dropdown({Text = "Farm Method", Options = {{code = "Under Map", label = "Under Map"},
		{code = "Teleport", label = "Teleport"}, {code = "Fast", label = "Fast"}}, Default = settings.method or "Under Map",
		Callback = function(value) if value == "Under Map" or value == "Teleport" or value == "Fast" then settings.method = value end end})
	for _, option in {{"Farm Speed", "speed", 8, 22, 21}, {"Teleport Speed", "tpSpeed", 10, 26, 25}, {"Fast Speed", "fastSpeed", 8, 24, 24}} do
		section:Slider({Text = option[1], Min = option[3], Max = option[4], Decimals = 0,
			Default = math.clamp(tonumber(settings[option[2]]) or option[5], option[3], option[4]),
			Callback = function(value) settings[option[2]] = value end})
	end
	section:Toggle({Text = "Auto Farm", Default = false, Callback = api.setEnabled})
	section:Toggle({Text = "Auto Rejoin on Kick", Default = settings.rejoin ~= false, Callback = function(value) settings.rejoin = not not value end})
	for _, option in {{"Pick Up Gun", "PickGun", true}, {"Shoot Murderer on full bag", "ShootFull", true},
		{"Auto-Respawn on full bag", "Respawn", false}, {"Avoid Murderer", "Avoid", false},
		{"Kill all on full bag (murder role)", "KillAura", false}} do
		section:Toggle({Text = option[1], Desc = option[2] == "ShootFull" and "Requires the separate shooting module." or nil, Default = option[3], Callback = api["set" .. option[2]]})
	end
	for _, option in {{"Zombies: shoot as Survivor", "zShoot"}, {"Zombies: Kill All as Zombie", "zKill"},
		{"Zombies: fling gun holders after reset", "zFling"}} do
		section:Toggle({Text = option[1], Desc = "Requires the separate Zombies module.", Default = settings[option[2]] ~= false, Callback = function(value) settings[option[2]] = not not value end})
	end
	local function format(value)
		value = math.floor(value)
		if value >= 1000000 then return string.format("%.1fm", value / 1000000) end
		if value >= 1000 then return string.format("%.1fk", value / 1000) end
		return tostring(value)
	end
	environment.task.spawn(function()
		local labels = {waiting = "Waiting", farming = "Farming", spectating = "Spectating", full = "Full bag"}
		while context.isAlive() do
			environment.task.wait(0.4)
			pcall(function()
				local values = {Session = format(api.getSession()), ["Coins / day"] = format(api.getRate() * 1440),
					Total = format(api.getTotal()), Status = (labels[api.getStatus()] or api.getStatus())}
				for name, card in cards do if card then card:Set(values[name]) end end
			end)
		end
	end)
end

local RoleFarm = {}

function RoleFarm.hold(context, state, value)
	value = not not value
	if value then state.acted = true end
	if state.holding == value then return end
	state.holding = value
	context.environment.getgenv().__pulseRoleFarmHold = value or nil
end

function RoleFarm.mine(context)
	local ok, roles = pcall(context.roles)
	if not ok or type(roles) ~= "table" then return nil, {} end
	local role = roles[context.player.Name]
	if type(role) ~= "table" or not role.Role or role.Dead == true or role.Killed == true then return nil, roles end
	return tostring(role.Role), roles
end

function RoleFarm.who(context, roles, roleName)
	for name, role in roles do
		if type(role) ~= "table" or not role.Role or role.Dead == true or role.Killed == true
			or not tostring(role.Role):lower():find(roleName) then continue end
		local player = context.players:FindFirstChild(name)
		local character = player and player ~= context.player and player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 then return player, character end
	end
	return nil, nil
end

function RoleFarm.lobby(context)
	local lobby = context.workspace:FindFirstChild("RegularLobby") or context.workspace:FindFirstChild("Lobby")
	if not lobby then return nil end
	local spawns = lobby:FindFirstChild("Spawns")
	local spawn = spawns and spawns:FindFirstChildWhichIsA("BasePart") or lobby:FindFirstChildWhichIsA("SpawnLocation", true)
	return spawn and spawn.CFrame + context.environment.Vector3.new(0, 4, 0) or nil
end

function RoleFarm.toLobby(context, state)
	local character = context.player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local destination = RoleFarm.lobby(context)
	if not root or not destination then return false end
	if (root.Position - destination.Position).Magnitude < 300 then return true end
	pcall(function()
		root.AssemblyLinearVelocity, root.AssemblyAngularVelocity = context.environment.Vector3.zero, context.environment.Vector3.zero
		root.CFrame = destination
	end)
	state.lastTp = context.environment.os.clock()
	return true
end

function RoleFarm.gun(context)
	local character = context.player.Character
	local gun = character and character:FindFirstChild("Gun")
	if gun then return gun, true end
	local backpack = context.player:FindFirstChildOfClass("Backpack")
	return backpack and backpack:FindFirstChild("Gun"), false
end

function RoleFarm.shoot(context, state, roles)
	local _, target = RoleFarm.who(context, roles, "murder")
	if not target then return false end
	local gun, equipped = RoleFarm.gun(context)
	if not gun then return false end
	if not equipped then
		local character = context.player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid then pcall(function() humanoid:EquipTool(gun) end) end
		return true
	end
	state.target = target.Name
	local globals = context.environment.getgenv()
	local aim = rawget(globals, "__pulseAimX")
	if type(aim) == "table" and aim.alive and type(aim.fireFor) == "function" then
		pcall(aim.fireFor, target, false, false)
		return true
	end
	if type(globals.__pulseShotMurder) == "function" then pcall(globals.__pulseShotMurder) end
	return true
end

function RoleFarm.stabAll(context, roles)
	local environment, character = context.environment, context.player.Character
	local knife = character and character:FindFirstChild("Knife")
	if not knife then
		local backpack = context.player:FindFirstChildOfClass("Backpack")
		local stored = backpack and backpack:FindFirstChild("Knife")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if stored and stored:IsA("Tool") and humanoid then pcall(function() humanoid:EquipTool(stored) end) end
		knife = character and character:FindFirstChild("Knife")
	end
	if not knife or not environment.firetouchinterest then return 0 end
	local handle = knife:FindFirstChild("Handle") or knife:FindFirstChildWhichIsA("BasePart")
	if not handle then return 0 end
	local count = 0
	for _, player in context.players:GetPlayers() do
		local role = player ~= context.player and roles[player.Name]
		if type(role) ~= "table" or role.Dead == true or role.Killed == true then continue end
		local target = player.Character
		local humanoid = target and target:FindFirstChildOfClass("Humanoid")
		if not humanoid or humanoid.Health <= 0 then continue end
		count += 1
		for _, name in {"HumanoidRootPart", "UpperTorso", "Torso", "LowerTorso", "Head"} do
			local part = target:FindFirstChild(name)
			if not part then continue end
			pcall(function()
				environment.firetouchinterest(handle, part, 0)
				environment.firetouchinterest(handle, part, 1)
				environment.firetouchinterest(part, handle, 0)
				environment.firetouchinterest(part, handle, 1)
			end)
		end
	end
	if count > 0 then pcall(function() knife:Activate() end) end
	return count
end

function RoleFarm.touch(context, drop)
	local character, environment = context.player.Character, context.environment
	if not character or not drop or not environment.firetouchinterest then return end
	for _, part in character:GetChildren() do
		if not part:IsA("BasePart") then continue end
		pcall(function() environment.firetouchinterest(part, drop, 0); environment.firetouchinterest(part, drop, 1) end)
	end
end

function RoleFarm.grab(context, state)
	local drop = context.drops.findDrop()
	if not drop then return false end
	local function alive()
		local character = context.player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		return humanoid and humanoid.Health > 0
	end
	local started = context.environment.os.clock()
	while context.environment.os.clock() - started < 0.6 and drop.Parent and not RoleFarm.gun(context) and alive() do
		RoleFarm.touch(context, drop)
		context.runService.Heartbeat:Wait()
	end
	if RoleFarm.gun(context) then return true end
	if not drop.Parent then return false end
	local character = context.player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root then return false end
	started = context.environment.os.clock()
	while context.environment.os.clock() - started < 1.2 and drop.Parent and not RoleFarm.gun(context) and alive() do
		pcall(function()
			root.AssemblyLinearVelocity = context.environment.Vector3.zero
			root.CFrame = context.environment.CFrame.new(drop.Position + context.environment.Vector3.new(0, 2.5, 0))
		end)
		RoleFarm.touch(context, drop)
		context.runService.Heartbeat:Wait()
	end
	local picked = RoleFarm.gun(context) ~= nil
	RoleFarm.toLobby(context, state)
	return picked
end

function RoleFarm.count(context, state, roles)
	for name, role in roles do
		if name == context.player.Name or type(role) ~= "table" then continue end
		if role.Dead ~= true and role.Killed ~= true then state.seen[name] = true; continue end
		if not state.seen[name] then continue end
		state.seen[name] = nil
		if state.state == "Killing" or state.state == "Shooting" and state.target == name then state.kills += 1 end
	end
end

function RoleFarm.expInnocent(context, state, roles)
	if RoleFarm.gun(context) then
		RoleFarm.toLobby(context, state)
		state.state = "Shooting"
		RoleFarm.shoot(context, state, roles)
		return
	end
	local _, sheriff = RoleFarm.who(context, roles, "sheriff")
	if not sheriff then _, sheriff = RoleFarm.who(context, roles, "hero") end
	local now = context.environment.os.clock()
	if sheriff and now >= state.flingWait and (state.flung[sheriff] or 0) < 4 then
		state.flung[sheriff] = (state.flung[sheriff] or 0) + 1
		state.state = "Flinging"
		local fling = rawget(context.environment.getgenv(), "__pulseFlingDown")
		local ok, result = false, nil
		if type(fling) == "function" then ok, result = pcall(fling, sheriff, 0.8, {home = RoleFarm.lobby(context)}) end
		state.flingWait = context.environment.os.clock() + (ok and result == true and 2.5 or 0.5)
		RoleFarm.toLobby(context, state)
		return
	end
	if context.drops.findDrop() then state.state = "Picking Gun"; RoleFarm.grab(context, state); return end
	RoleFarm.toLobby(context, state)
	state.state = "Surviving"
end

function RoleFarm.step(context, state)
	local enabled = state.on
	if not (enabled.inno or enabled.sheriff or enabled.murder or enabled.exp) then
		state.state, state.role = "Off", nil
		RoleFarm.hold(context, state, false)
		return
	end
	local role, roles = RoleFarm.mine(context)
	state.role = role
	local character = context.player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not role or not humanoid or humanoid.Health <= 0 then
		state.state = "Waiting"
		RoleFarm.hold(context, state, false)
		if not role then table.clear(state.seen) end
		return
	end
	RoleFarm.count(context, state, roles)
	local name = role:lower()
	if name:find("murder") and (enabled.murder or enabled.exp) then
		RoleFarm.hold(context, state, true)
		state.state = "Killing"
		RoleFarm.stabAll(context, roles)
		return
	end
	if name == "sheriff" and (enabled.sheriff or enabled.exp) or name == "hero" and enabled.exp then
		RoleFarm.hold(context, state, true)
		RoleFarm.toLobby(context, state)
		state.state = "Shooting"
		RoleFarm.shoot(context, state, roles)
		return
	end
	if name == "hero" and enabled.inno then
		RoleFarm.hold(context, state, true)
		RoleFarm.toLobby(context, state)
		state.state = "Surviving"
		return
	end
	if name ~= "hero" and not name:find("murder") and name ~= "sheriff" and enabled.exp then
		RoleFarm.hold(context, state, true)
		RoleFarm.expInnocent(context, state, roles)
		return
	end
	if name ~= "hero" and not name:find("murder") and name ~= "sheriff" and enabled.inno then
		RoleFarm.hold(context, state, true)
		RoleFarm.toLobby(context, state)
		state.state = "Surviving"
		return
	end
	RoleFarm.hold(context, state, false)
	state.state = "Waiting"
end

function RoleFarm.install(context)
	local environment, globals = context.environment, context.environment.getgenv()
	local state = {on = {inno = false, sheriff = false, murder = false, exp = false}, state = "Off", role = nil,
		log = {}, drops = {}, holding = false, acted = false, wins = 0, kills = 0, seen = {},
		flung = setmetatable({}, {__mode = "k"}), flingWait = 0, lastTp = 0, conns = {}}
	state.say = function(message)
		table.insert(state.log, string.format("%s %s", environment.os.date("%H:%M:%S"), tostring(message)))
		if #state.log > 40 then table.remove(state.log, 1) end
	end
	state.mine = function() return RoleFarm.mine(context) end
	state.hold = function(value) RoleFarm.hold(context, state, value) end
	state.step = function() return RoleFarm.step(context, state) end
	state.toLobby = function() return RoleFarm.toLobby(context, state) end
	state.gun = function() return RoleFarm.gun(context) end
	state.shoot = function(roles) return RoleFarm.shoot(context, state, roles) end
	state.stabAll = function(roles) return RoleFarm.stabAll(context, roles) end
	globals.__pulseRoleFarm = state
	environment.task.spawn(function()
		while context.isAlive() do
			environment.task.wait(0.1)
			local ok, message = pcall(RoleFarm.step, context, state)
			if not ok then pcall(state.say, "ERR " .. tostring(message)); environment.task.wait(1) end
		end
		RoleFarm.hold(context, state, false)
	end)
	environment.task.spawn(function()
		local remotes = context.storage:WaitForChild("Remotes", 30)
		local gameplay = remotes and remotes:WaitForChild("Gameplay", 30)
		local victory = gameplay and gameplay:WaitForChild("VictoryScreen", 30)
		if not victory or not context.isAlive() then return end
		table.insert(state.conns, context.connect(victory.OnClientEvent, function(_, mode, winner)
			local sounds = rawget(globals, "__pulseGameSounds")
			local winners = type(sounds) == "table" and sounds.WIN and sounds.WIN[tostring(mode)]
			if state.acted and winners and winners[tostring(winner)] == true then state.wins += 1 end
			pcall(state.say, "END " .. tostring(mode) .. " " .. tostring(winner))
			state.acted = false
		end))
	end)
	local function stop()
		state.on.inno, state.on.sheriff, state.on.murder, state.on.exp = false, false, false, false
		RoleFarm.hold(context, state, false)
		for _, connection in state.conns do pcall(function() connection:Disconnect() end) end
		globals.__pulseRoleFarmUI = nil
	end
	return state, stop
end

function RoleFarm.controls(context, state)
	local section, environment = context.section, context.environment
	section:Header("Role Stats")
	local grid, cards = section:Grid({Columns = 2, Height = 66, MinWidth = 150}), {}
	for _, options in {{"Role", "Accent", "user-round"}, {"Status", "Success", "activity"},
		{"Wins", "Warning", "trophy"}, {"Kills", "Info", "swords"}, {"Level", "Accent", "chart-no-axes-column"},
		{"Prestige", "Warning", "crown"}} do
		pcall(function() cards[options[1]] = grid:Card({Name = options[1], Value = "-", Tone = options[2], Icon = options[3]}) end)
	end
	section:Header("Role Farm")
	for _, option in {{"Innocent Win Farm", "inno"}, {"Sheriff Win Farm", "sheriff"},
		{"Murderer Kill Farm", "murder"}, {"EXP Farm", "exp"}} do
		section:Toggle({Text = option[1], Desc = (option[2] == "sheriff" or option[2] == "exp") and "Shooting and fling helpers are unavailable." or nil, Default = false, Callback = function(value) state.on[option[2]] = value end})
	end
	local prestige = {on = false, last = 0, done = 0}
	state.prestige = prestige
	section:Toggle({Text = "Auto Prestige", Default = false, Callback = function(value) prestige.on = not not value end})
	local numerals = {[0] = "0", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"}
	local function level()
		if prestige.pd == nil then
			prestige.pd = false
			pcall(function()
				local modules = context.storage:WaitForChild("Modules", 5)
				prestige.lm = environment.require(modules:WaitForChild("LevelModule", 5))
				prestige.pd = environment.require(modules:WaitForChild("ProfileData", 5))
			end)
		end
		if not prestige.pd or not prestige.lm then return nil, nil end
		local ok, value = pcall(prestige.lm.GetLevel, prestige.pd.NewXP)
		return ok and tonumber(value) or nil, tonumber(prestige.pd.Prestige) or 0
	end
	environment.task.spawn(function()
		while context.isAlive() do
			environment.task.wait(2)
			pcall(function()
				local current, rank = level()
				if not current then return end
				prestige.level, prestige.pres = current, rank
				if not prestige.on or current < 100 or rank >= 10 or environment.os.clock() - prestige.last <= 15 then return end
				local remotes = context.storage:FindFirstChild("Remotes")
				local inventory = remotes and remotes:FindFirstChild("Inventory")
				local remote = inventory and inventory:FindFirstChild("Prestige")
				if not remote or not remote:IsA("RemoteEvent") then return end
				prestige.last = environment.os.clock()
				remote:FireServer()
				prestige.done += 1
			end)
		end
	end)
	environment.task.spawn(function()
		while context.isAlive() do
			environment.task.wait(0.4)
			pcall(function()
				local values = {Role = state.role and (state.role) or "-", Status = (state.state),
					Wins = state.wins, Kills = state.kills, Level = prestige.level or "-",
					Prestige = prestige.pres and (numerals[prestige.pres] or tostring(prestige.pres)) or "-"}
				for name, card in cards do if card then card:Set(tostring(values[name])) end end
			end)
		end
	end)
end

local BoxFarm = {}
local BOX_CURRENCIES = {"HalloweenKey2026", "Key", "Candies2026", "Coins"}
local BOX_LABELS = {Candies2026 = "Candies", HalloweenKey2026 = "Halloween Key", Coins = "Coins", Key = "Key", Gems = "Gems"}

function BoxFarm.data(context, state)
	if not state.database then
		pcall(function()
			local database = context.storage:FindFirstChild("Database")
			state.database = context.environment.require(database:FindFirstChild("Sync"))
		end)
	end
	if not state.profile then
		pcall(function()
			local modules = context.storage:FindFirstChild("Modules")
			state.profile = context.environment.require(modules:FindFirstChild("ProfileData"))
		end)
	end
	return state.database, state.profile
end

function BoxFarm.catalog(context, state)
	local database = BoxFarm.data(context, state)
	local boxes = {}
	if not database then return boxes end
	for id, item in database.NewShop or {} do
		if type(item) ~= "table" or item.Type ~= "MysteryBox" or type(item.Price) ~= "table" or item.Price.Robux ~= nil or next(item.Price) == nil then continue end
		local description = database.MysteryBox and database.MysteryBox[id]
		table.insert(boxes, {id = id, name = tostring(description and (description.ItemName or description.Name) or id),
			price = item.Price, order = tonumber(item.LayoutOrder) or 999})
	end
	if #boxes == 0 then
		for id, item in database.Shop and database.Shop.Weapons or {} do
			local description = database.MysteryBox and database.MysteryBox[id]
			if not description or type(item) ~= "table" or type(item.Price) ~= "table" or item.Price.Robux ~= nil then continue end
			table.insert(boxes, {id = id, name = tostring(description.ItemName or description.Name or id), price = item.Price, order = 999})
		end
	end
	table.sort(boxes, function(first, second)
		if first.order ~= second.order then return first.order < second.order end
		return first.name < second.name
	end)
	return boxes
end

function BoxFarm.balance(context, state, currency)
	local _, profile = BoxFarm.data(context, state)
	if not profile then return 0 end
	local value
	pcall(function() value = profile[currency] end)
	if type(value) ~= "number" then pcall(function() value = profile.Materials.Owned[currency] end) end
	if type(value) ~= "number" then pcall(function() value = profile.Weapons.Owned[currency] end) end
	return tonumber(value) or 0
end

function BoxFarm.currency(context, state, box)
	if not box then return nil end
	local selected = context.configuration.boxes.cur
	if selected ~= "Auto" then
		local price = box.price[selected]
		if price and BoxFarm.balance(context, state, selected) >= price then return selected, price end
		return nil, price, selected
	end
	local first
	for _, currency in BOX_CURRENCIES do
		local price = box.price[currency]
		if not price then continue end
		first = first or currency
		if BoxFarm.balance(context, state, currency) >= price then return currency, price end
	end
	return nil, nil, first
end

function BoxFarm.find(context, state, id)
	for _, box in BoxFarm.catalog(context, state) do if box.id == id then return box end end
	return nil
end

function BoxFarm.open(context, state)
	local settings = context.configuration.boxes
	local box = BoxFarm.find(context, state, settings.id)
	if not box then state.state = "Off"; return false end
	local currency = BoxFarm.currency(context, state, box)
	if not currency then state.state = "Not enough"; return false end
	state.state = "Opening"
	local remotes = context.storage:FindFirstChild("Remotes")
	local shop = remotes and remotes:FindFirstChild("Shop")
	local open = shop and shop:FindFirstChild("OpenCrate")
	if not open then state.state = "Off"; return false end
	local ok, reward = pcall(function() return open:InvokeServer(box.id, "MysteryBox", currency) end)
	if not ok or not reward then state.state = "Not enough"; return false end
	state.opened, state.last = state.opened + 1, reward
	local database = BoxFarm.data(context, state)
	local weapon = database and database.Weapons and database.Weapons[reward]
	state.lastName, state.lastRarity = tostring(weapon and (weapon.ItemName or weapon.Name) or reward), weapon and weapon.Rarity or nil
	if settings.anim then
		pcall(function()
			local controller = shop:FindFirstChild("BoxController")
			if controller then controller:Fire({{MysteryBoxId = box.id, RewardedItemId = reward}}) end
		end)
	end
	local rare = {Legendary = true, Godly = true, Ancient = true, Unique = true, Vintage = true, Chroma = true}
	if state.lastRarity and rare[tostring(state.lastRarity)] then
		pcall(function()
			local window = context.window
			if window then window:Notify({Title = tostring(state.lastRarity) .. ": " .. state.lastName, Kind = "success"}) end
		end)
	end
	return true
end

function BoxFarm.install(context)
	local settings, environment = context.configuration, context.environment
	settings.boxes = type(settings.boxes) == "table" and settings.boxes or {}
	if type(settings.boxes.id) ~= "string" then settings.boxes.id = "Halloween2026Box" end
	if type(settings.boxes.cur) ~= "string" then settings.boxes.cur = "Auto" end
	if tonumber(settings.boxes.delay) == nil then settings.boxes.delay = 1 end
	local state = {on = false, opened = 0, state = "Off", busy = false}
	state.openOnce = function() return BoxFarm.open(context, state) end
	environment.getgenv().__pulseBoxes = state
	environment.task.spawn(function()
		while context.isAlive() do
			if state.on and not state.busy then
				state.busy = true
				local ok, opened = pcall(BoxFarm.open, context, state)
				state.busy = false
				environment.task.wait(ok and opened and math.clamp(tonumber(settings.boxes.delay) or 1, 0.5, 10) or 2.5)
				continue
			end
			if not state.on and not state.busy then state.state = "Off" end
			environment.task.wait(0.3)
		end
	end)
	return state, function() state.on = false; environment.getgenv().__pulseBoxUI = nil end
end

function BoxFarm.controls(context, state)
	local section, settings, environment = context.section, context.configuration.boxes, context.environment
	section:Header("Boxes Stats")
	local grid, cards = section:Grid({Columns = 2, Height = 66, MinWidth = 150}), {}
	for _, options in {{"Opened", "Accent", "package-open"}, {"Status", "Success", "activity"},
		{"Balance", "Warning", "wallet"}, {"Last Drop", "Info", "gift"}} do
		pcall(function() cards[options[1]] = grid:Card({Name = (options[1]), Value = "-", Tone = options[2], Icon = options[3]}) end)
	end
	section:Header("Boxes")
	local options = {}
	for _, box in BoxFarm.catalog(context, state) do table.insert(options, {code = box.id, label = box.name}) end
	if #options == 0 then options[1] = {code = "Halloween2026Box", label = "Halloween Box '26"} end
	section:Dropdown({Text = "Box", Options = options, Default = settings.id, Callback = function(value) if type(value) == "string" then settings.id = value end end})
	section:Dropdown({Text = "Pay With", Options = {{code = "Auto", label = "Auto"}, {code = "Candies2026", label = "Candies"},
		{code = "HalloweenKey2026", label = "Halloween Key"}, {code = "Coins", label = "Coins"},
		{code = "Key", label = "Key"}, {code = "Gems", label = "Gems"}}, Default = settings.cur,
		Callback = function(value) if type(value) == "string" then settings.cur = value end end})
	section:Slider({Text = "Open Delay", Min = 0.5, Max = 5, Default = math.clamp(tonumber(settings.delay) or 1, 0.5, 5), Decimals = 1, Suffix = " s",
		Callback = function(value) settings.delay = value end})
	section:Toggle({Text = "Show Animation", Default = settings.anim == true, Callback = function(value) settings.anim = not not value end})
	section:Toggle({Text = "Auto Open", Default = false, Callback = function(value) state.on = not not value end})
	section:Button({Text = "Open Once", Callback = function()
		if state.busy then return end
		environment.task.spawn(function() state.busy = true; pcall(BoxFarm.open, context, state); state.busy = false end)
	end})
	environment.task.spawn(function()
		while context.isAlive() do
			environment.task.wait(0.5)
			pcall(function()
				local box = BoxFarm.find(context, state, settings.id)
				local currency, _, fallback = BoxFarm.currency(context, state, box)
				currency = currency or fallback
				local balance = currency and tostring(math.floor(BoxFarm.balance(context, state, currency))) .. " "
					.. (BOX_LABELS[currency] or currency) or "-"
				local values = {Opened = tostring(state.opened), Status = (state.state), Balance = balance, ["Last Drop"] = state.lastName}
				for name, card in cards do if card and values[name] then card:Set(values[name]) end end
			end)
		end
	end)
end

local Optimizer = {}
local OPTIMIZER_EFFECTS = {ParticleEmitter = true, Beam = true, Trail = true, Fire = true, Smoke = true, Sparkles = true}
local OPTIMIZER_PROPERTIES = {shadow = "CastShadow", lshadow = "Shadows", light = "Enabled", fx = "Enabled",
	wrap = "Enabled", mtex = "TextureID", acc = "LocalTransparencyModifier"}

function Optimizer.install(context)
	local settings = Optimizer.initialize(context.configuration)
	local state = {
		context = context,
		settings = settings,
		quality = context.environment.UserSettings():GetService("UserGameSettings"),
		saved = {},
		global = {},
	}

	for _, name in {"shadow", "lshadow", "light", "fx", "tex", "mtex", "plastic", "acc", "wrap", "post"} do
		state.saved[name] = {}
	end

	Optimizer.installControls(state)
	Optimizer.connect(state)
	context.environment.task.defer(function()
		Optimizer.applyGlobals(state)
		Optimizer.sweep(state)
	end)

	return function() Optimizer.stop(state) end
end

function Optimizer.initialize(configuration)
	local settings = configuration.optim or {}
	configuration.optim = settings
	settings.fpsunlock = settings.fpsunlock or false

	if settings.darken == nil then settings.darken = 45 end
	if settings.on == true and settings.migrated2 == nil then
		settings.gfxLow = settings.lowquality ~= false
		settings.noShadows = settings.shadows ~= false
		settings.noFx = settings.particles ~= false
		settings.noTex = settings.textures ~= false
		settings.stopAnims = settings.anims ~= false
		settings.plastic = settings.materials == true
		settings.antiGlare = true
	end

	settings.migrated2, settings.on = true, false
	for _, key in {"gfxLow", "noShadows", "noLights", "noPost", "noFx", "noTex", "plastic", "simplePlayers", "stopAnims", "bgSaver", "antiGlare"} do
		if settings[key] == nil then settings[key] = false end
	end

	return settings
end

function Optimizer.save(state, name, object, value)
	if state.saved[name][object] == nil then state.saved[name][object] = value end
end

function Optimizer.restore(state, name)
	local objects = state.saved[name]
	state.saved[name] = {}

	for object, value in objects do
		pcall(function()
			if not object.Parent then return end
			if OPTIMIZER_PROPERTIES[name] then
				object[OPTIMIZER_PROPERTIES[name]] = value
				return
			end
			if name == "post" then
				local property = object:IsA("Atmosphere") and "Density" or "Enabled"
				object[property] = value
				return
			end
			if name == "tex" then
				local property = object.ClassName == "SpecialMesh" and "TextureId" or "Transparency"
				object[property] = value
				return
			end
			if name == "plastic" then object.Material, object.Reflectance = value[1], value[2] end
		end)
	end
end

function Optimizer.skip(state, object)
	local context = state.context
	local workspace, lighting = context.workspace, context.lighting
	if workspace.CurrentCamera and object:IsDescendantOf(workspace.CurrentCamera) then return true end
	if context.player.Character and object:IsDescendantOf(context.player.Character) then return true end

	local ancestor = object
	while ancestor and ancestor ~= workspace and ancestor ~= lighting do
		if ancestor.Name:sub(1, 5) == "Pulse" then return true end
		ancestor = ancestor.Parent
	end

	return false
end

function Optimizer.otherCharacter(state, object)
	local context = state.context
	local model = object:FindFirstAncestorOfClass("Model")

	while model do
		if model:FindFirstChildOfClass("Humanoid") then
			local player = context.players:GetPlayerFromCharacter(model)
			return player ~= nil and player ~= context.player
		end
		model = model.Parent and model.Parent:FindFirstAncestorOfClass("Model")
	end

	return false
end

function Optimizer.touchPart(state, object)
	local settings, enum = state.settings, state.context.environment.Enum
	if settings.noShadows and object.CastShadow then
		Optimizer.save(state, "shadow", object, true)
		object.CastShadow = false
	end
	if settings.plastic and (object.Material ~= enum.Material.SmoothPlastic or object.Reflectance ~= 0)
		and object.Material ~= enum.Material.ForceField and object.Material ~= enum.Material.Neon then
		Optimizer.save(state, "plastic", object, {object.Material, object.Reflectance})
		object.Material, object.Reflectance = enum.Material.SmoothPlastic, 0
	end
	if settings.noTex and object.ClassName == "MeshPart" and object.TextureID ~= "" then
		Optimizer.save(state, "mtex", object, object.TextureID)
		object.TextureID = ""
	end
	if settings.simplePlayers and object:FindFirstAncestorOfClass("Accessory") and Optimizer.otherCharacter(state, object) then
		Optimizer.save(state, "acc", object, object.LocalTransparencyModifier)
		object.LocalTransparencyModifier = 1
	end
end

function Optimizer.touch(state, object)
	local settings, class = state.settings, object.ClassName
	local isPart, isLight = object:IsA("BasePart"), object:IsA("Light")
	if not (isPart or isLight or OPTIMIZER_EFFECTS[class] or class == "Decal" or class == "Texture" or class == "SpecialMesh" or class == "WrapLayer") then return end
	if Optimizer.skip(state, object) then return end

	pcall(function()
		if isPart then
			Optimizer.touchPart(state, object)
			return
		end
		if isLight then
			if settings.noLights and object.Enabled then
				Optimizer.save(state, "light", object, true)
				object.Enabled = false
			end
			if settings.noShadows and object.Shadows then
				Optimizer.save(state, "lshadow", object, true)
				object.Shadows = false
			end
			return
		end
		if OPTIMIZER_EFFECTS[class] then
			if settings.noFx and object.Enabled then
				Optimizer.save(state, "fx", object, true)
				object.Enabled = false
			end
			return
		end
		if class == "WrapLayer" then
			if settings.simplePlayers and object.Enabled and Optimizer.otherCharacter(state, object) then
				Optimizer.save(state, "wrap", object, true)
				object.Enabled = false
			end
			return
		end
		if not settings.noTex then return end
		if class == "SpecialMesh" and object.TextureId ~= "" then
			Optimizer.save(state, "tex", object, object.TextureId)
			object.TextureId = ""
		end
		if class ~= "SpecialMesh" and object.Transparency < 1 then
			Optimizer.save(state, "tex", object, object.Transparency)
			object.Transparency = 1
		end
	end)
end

function Optimizer.sweep(state)
	local settings, context = state.settings, state.context
	if not (settings.noShadows or settings.noLights or settings.noFx or settings.noTex or settings.plastic or settings.simplePlayers) then return end

	context.environment.task.spawn(function()
		for index, object in context.workspace:GetDescendants() do
			Optimizer.touch(state, object)
			if index % 600 == 0 then context.environment.task.wait() end
		end
	end)
end

function Optimizer.glare(state)
	local environment, lighting = state.context.environment, state.context.lighting
	local settings, global = state.settings, state.global
	if environment.getgenv().__pulseVisOwns == true then return end

	pcall(function()
		if not settings.antiGlare then
			if global.light then
				lighting.Brightness, lighting.Ambient, lighting.OutdoorAmbient = global.light[1], global.light[2], global.light[3]
				global.light = nil
			end
			return
		end

		global.light = global.light or {lighting.Brightness, lighting.Ambient, lighting.OutdoorAmbient}
		local darken = math.clamp((tonumber(settings.darken) or 0) / 100, 0, 1)
		local black = environment.Color3.new(0, 0, 0)
		lighting.Brightness = global.light[1] * (1 - darken * 0.8)
		lighting.Ambient = global.light[2]:Lerp(black, darken)
		lighting.OutdoorAmbient = global.light[3]:Lerp(black, darken)
	end)
end

function Optimizer.applyGlobals(state)
	local context, settings, global = state.context, state.settings, state.global
	local quality, lighting = state.quality, context.lighting

	pcall(function()
		if settings.gfxLow then
			if global.quality == nil then global.quality = quality.SavedQualityLevel end
			quality.SavedQualityLevel = context.environment.Enum.SavedQualitySetting.QualityLevel1
			return
		end
		if global.quality ~= nil then quality.SavedQualityLevel, global.quality = global.quality, nil end
	end)
	pcall(function()
		if settings.noShadows then
			if global.shadows == nil then global.shadows = lighting.GlobalShadows end
			lighting.GlobalShadows = false
			return
		end
		if global.shadows ~= nil then lighting.GlobalShadows, global.shadows = global.shadows, nil end
	end)
	pcall(function()
		if not settings.noPost then Optimizer.restore(state, "post"); return end
		for _, object in lighting:GetChildren() do
			if object.Name:sub(1, 5) == "Pulse" then continue end
			if object:IsA("PostEffect") and object.Enabled then
				Optimizer.save(state, "post", object, true)
				object.Enabled = false
			end
			if object:IsA("Atmosphere") and object.Density > 0 then
				Optimizer.save(state, "post", object, object.Density)
				object.Density = 0
			end
		end
	end)
	Optimizer.glare(state)
end

function Optimizer.setFps(state, value)
	local setfpscap = state.context.environment.setfpscap
	if type(setfpscap) == "function" then pcall(setfpscap, value) end
end

function Optimizer.render3d(state)
	local context, settings = state.context, state.settings
	local environment = context.environment
	pcall(function() context.runService:Set3dRenderingEnabled(not settings.no3d) end)
	if type(environment.setfpscap) ~= "function" then return end

	pcall(function()
		if settings.no3d then
			if state.renderingCap == nil and type(environment.getfpscap) == "function" then state.renderingCap = environment.getfpscap() end
			Optimizer.setFps(state, math.clamp(tonumber(settings.no3dFps) or 15, 5, 60))
			return
		end
		Optimizer.setFps(state, settings.fpsunlock and 9999 or state.renderingCap or 240)
		state.renderingCap = nil
	end)
end

function Optimizer.installControls(state)
	local section, settings = state.context.section, state.settings
	section:Header("Optimizer")

	local function toggle(text, key, categories, globals)
		section:Toggle({Text = text, Default = settings[key] == true, Callback = function(enabled)
			local previous = settings[key] == true
			settings[key] = not not enabled
			if globals then Optimizer.applyGlobals(state) end
			if categories and enabled and not previous then Optimizer.sweep(state) end
			if categories and not enabled and previous then
				for _, category in categories do Optimizer.restore(state, category) end
			end
		end})
	end

	toggle("No Shadows", "noShadows", {"shadow", "lshadow"}, true)
	toggle("No Map Lights", "noLights", {"light"})
	toggle("No Post Effects", "noPost", nil, true)
	toggle("No Particles", "noFx", {"fx"})
	toggle("No Textures", "noTex", {"tex", "mtex"})
	toggle("Plastic Materials", "plastic", {"plastic"})
	section:Toggle({Text = "Anti-Glare", Default = settings.antiGlare == true, Callback = function(enabled)
		settings.antiGlare = not not enabled
		Optimizer.glare(state)
	end, Settings = function()
		section:Slider({Text = "Darken", Min = 0, Max = 100, Default = settings.darken, Decimals = 0, Callback = function(value)
			settings.darken = value
			Optimizer.glare(state)
		end})
	end})

	section:Header("Performance")
	section:Toggle({Text = "FPS Unlocker (9999)", Default = settings.fpsunlock, Callback = function(enabled)
		settings.fpsunlock = not not enabled
		if enabled then Optimizer.setFps(state, 9999) end
	end})
	toggle("Low Graphics", "gfxLow", nil, true)
	toggle("Simple Players", "simplePlayers", {"acc", "wrap"})
	toggle("Stop Animations (others)", "stopAnims")
	toggle("Background Saver", "bgSaver")
	section:Toggle({Text = "Disable 3D Rendering", Default = settings.no3d == true, Callback = function(enabled)
		local previous = settings.no3d == true
		settings.no3d = not not enabled
		if enabled or previous then Optimizer.render3d(state) end
	end, Settings = function()
		section:Slider({Text = "FPS Cap", Min = 5, Max = 60, Default = math.clamp(tonumber(settings.no3dFps) or 15, 5, 60), Decimals = 0, Callback = function(value)
			settings.no3dFps = value
			if settings.no3d then Optimizer.setFps(state, value) end
		end})
	end})
end

function Optimizer.connect(state)
	local context, settings = state.context, state.settings
	local environment, quality = context.environment, state.quality
	context.connect(context.workspace.DescendantAdded, function(object)
		if settings.noShadows or settings.noLights or settings.noFx or settings.noTex or settings.plastic or settings.simplePlayers then
			environment.task.defer(Optimizer.touch, state, object)
		end
	end)
	context.connect(context.lighting.ChildAdded, function()
		if settings.noPost then environment.task.defer(Optimizer.applyGlobals, state) end
	end)
	context.connect(quality:GetPropertyChangedSignal("SavedQualityLevel"), function()
		if settings.gfxLow and quality.SavedQualityLevel ~= environment.Enum.SavedQualitySetting.QualityLevel1 then
			state.global.quality = quality.SavedQualityLevel
			environment.task.defer(function()
				if settings.gfxLow then pcall(function() quality.SavedQualityLevel = environment.Enum.SavedQualitySetting.QualityLevel1 end) end
			end)
		end
	end)
	context.connect(context.inputService.WindowFocusReleased, function() Optimizer.focusReleased(state) end)
	context.connect(context.inputService.WindowFocused, function() Optimizer.focused(state) end)
	environment.task.spawn(function() Optimizer.stopAnimations(state) end)
	environment.task.spawn(function()
		while context.isAlive() do
			environment.task.wait(2)
			if settings.fpsunlock and not state.backgroundOff then Optimizer.setFps(state, 9999) end
		end
	end)
end

function Optimizer.focusReleased(state)
	local context, settings = state.context, state.settings
	if not settings.bgSaver or state.backgroundOff then return end

	state.backgroundOff = true
	pcall(function()
		local getfpscap = context.environment.getfpscap
		state.backgroundCap = type(getfpscap) == "function" and getfpscap() or (settings.fpsunlock and 9999 or 240)
	end)
	pcall(function() context.runService:Set3dRenderingEnabled(false) end)
	Optimizer.setFps(state, 10)
end

function Optimizer.focused(state)
	local context, settings = state.context, state.settings
	if not state.backgroundOff then return end

	state.backgroundOff = false
	pcall(function() context.runService:Set3dRenderingEnabled(not settings.no3d) end)
	local fps = settings.fpsunlock and 9999 or state.backgroundCap or 240
	if settings.no3d then fps = math.clamp(tonumber(settings.no3dFps) or 15, 5, 60) end
	Optimizer.setFps(state, fps)
end

function Optimizer.stopAnimations(state)
	local context, settings = state.context, state.settings
	while context.isAlive() do
		context.environment.task.wait(0.3)
		if not settings.stopAnims then continue end
		for _, player in context.players:GetPlayers() do
			local humanoid = player ~= context.player and player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
			if not animator then continue end
			for _, track in animator:GetPlayingAnimationTracks() do pcall(function() track:Stop(0) end) end
		end
	end
end

function Optimizer.stop(state)
	local context, settings, global = state.context, state.settings, state.global
	for name in state.saved do Optimizer.restore(state, name) end
	pcall(function() if global.quality ~= nil then state.quality.SavedQualityLevel = global.quality end end)
	pcall(function() if global.shadows ~= nil then context.lighting.GlobalShadows = global.shadows end end)
	pcall(function()
		if global.light then context.lighting.Brightness, context.lighting.Ambient, context.lighting.OutdoorAmbient = global.light[1], global.light[2], global.light[3] end
	end)
	if state.backgroundOff then
		pcall(function() context.runService:Set3dRenderingEnabled(true) end)
		if state.backgroundCap then Optimizer.setFps(state, state.backgroundCap) end
	end
	if settings.no3d then
		pcall(function() context.runService:Set3dRenderingEnabled(true) end)
		Optimizer.setFps(state, settings.fpsunlock and 9999 or state.renderingCap or 240)
	end
end

local function bindIsland(context, wind, screen, panel, position, width, height, activate)
	local new, enum = wind.Creator.New, context.environment.Enum
	local offset, margin = context.environment.UDim2.fromOffset, 10
	local moved = false
	-- Store fractions of the available travel so resizing or rotating keeps it on screen.
	local scale = new("UIScale", {Parent = panel})
	local travelX, travelY = 0, 0
	local drag
	local function place()
		position.x, position.y = math.clamp(position.x, 0, 1), math.clamp(position.y, 0, 1)
		panel.Position = offset(margin + math.round(travelX * position.x), margin + math.round(travelY * position.y))
	end
	local function resize()
		local size = screen.AbsoluteSize
		if size.X <= 0 or size.Y <= 0 then return end
		drag = nil
		scale.Scale = math.clamp((size.X - 2 * margin) / width, 0.1, 1)
		travelX = math.max(0, size.X - width * scale.Scale - 2 * margin)
		travelY = math.max(0, size.Y - height * scale.Scale - 2 * margin)
		place()
	end
	resize()
	context.connect(screen:GetPropertyChangedSignal("AbsoluteSize"), resize)
	local inputs = enum.UserInputType
	context.connect(panel.InputBegan, function(input)
		if drag or (input.UserInputType ~= inputs.MouseButton1 and input.UserInputType ~= inputs.Touch) then return end
		moved = false
		drag = {input = input, start = input.Position, x = position.x, y = position.y}
	end)
	context.connect(context.inputService.InputChanged, function(input)
		if not drag then return end
		if input ~= drag.input and not (drag.input.UserInputType == inputs.MouseButton1 and input.UserInputType == inputs.MouseMovement) then return end
		local delta = input.Position - drag.start
		if not moved and delta.X * delta.X + delta.Y * delta.Y < 36 then return end
		moved = true
		if travelX > 0 then position.x = drag.x + delta.X / travelX end
		if travelY > 0 then position.y = drag.y + delta.Y / travelY end
		place()
	end)
	context.connect(context.inputService.InputEnded, function(input)
		if drag and input == drag.input then
			drag = nil
			if moved then context.changed() end
		end
	end)
	if activate then
		context.connect(panel.Activated, function()
			if not moved and context.isAlive() then activate() end
		end)
	end
	context.connect(context.inputService.WindowFocusReleased, function() drag = nil end)
	return function(x, y)
		drag = nil
		if x and y then
			position.x, position.y = x, y
			place()
			context.changed()
		end
	end
end

local function installHubIsland(context, wind, window, track)
	local env, new = context.environment, wind.Creator.New
	local offset = env.UDim2.fromOffset
	local screen = new("ScreenGui", {
		Name = "OnyxHubIsland", ResetOnSpawn = false, DisplayOrder = wind.ScreenGui.DisplayOrder + 1,
		ScreenInsets = env.Enum.ScreenInsets.CoreUISafeInsets, Parent = wind.ScreenGui.Parent,
	})
	track(function() screen:Destroy() end)
	local width, height = 148, 44
	local button = new("TextButton", {
		Name = "ToggleHub", Parent = screen, Size = offset(width, height), Text = "", Active = true,
		AutoButtonColor = false, ThemeTag = {BackgroundColor3 = "ElementBackground"},
	})
	local corner = new("UICorner", {Parent = button, CornerRadius = env.UDim.new(0, 16)})
	new("UIStroke", {Parent = button, ApplyStrokeMode = env.Enum.ApplyStrokeMode.Border,
		Thickness = 1, Transparency = 0.84, ThemeTag = {Color = "Text"}})
	local diamond = new("Frame", {
		Parent = button, Position = offset(16, 15), Size = offset(14, 14), Rotation = 45,
		ThemeTag = {BackgroundColor3 = "Primary"},
	})
	new("UICorner", {Parent = diamond, CornerRadius = env.UDim.new(0, 4)})
	new("TextLabel", {
		Parent = button, Position = offset(40, 0), Size = offset(78, height), BackgroundTransparency = 1,
		Text = "Winter Farm", TextSize = 15, TextXAlignment = env.Enum.TextXAlignment.Left,
		FontFace = env.Font.new(wind.Creator.Font, env.Enum.FontWeight.SemiBold), ThemeTag = {TextColor3 = "Text"},
	})
	local function bar(w, h)
		local line = new("Frame", {Parent = button, Size = offset(w, h),
			Position = offset(126 - w / 2, 22 - h / 2), ThemeTag = {BackgroundColor3 = "Text"}})
		new("UICorner", {Parent = line, CornerRadius = env.UDim.new(0, 1)})
		return line
	end
	bar(12, 2)
	local vertical = bar(2, 12)
	vertical.Visible = window.Closed == true
	-- Keep the plus/minus in sync with the menu key and the title bar.
	window:OnOpen(function() if context.isAlive() then vertical.Visible = false end end)
	window:OnClose(function() if context.isAlive() then vertical.Visible = true end end)
	local reset = bindIsland(context, wind, screen, button, context.configuration.hubIsland, width, height, function()
		window:Toggle()
	end)
	local native = window.OpenButtonMain
	local holder = native and native.Button and native.Button.Parent
	local position = context.configuration.windButton
	local function placeNative()
		if not holder then return end
		local size = wind.ScreenGui.AbsoluteSize
		local w, h = math.max(0, size.X - 200), math.max(0, size.Y - 120)
		holder.Position = env.UDim2.fromOffset(12 + math.round(w * math.clamp(position.x, 0, 1)),
			60 + math.round(h * math.clamp(position.y, 0, 1)))
	end
	if holder then
		placeNative()
		context.connect(wind.ScreenGui:GetPropertyChangedSignal("AbsoluteSize"), placeNative)
		context.connect(holder:GetPropertyChangedSignal("Position"), function()
			local size, point = wind.ScreenGui.AbsoluteSize, holder.Position
			if size.X > 200 then position.x = math.clamp((point.X.Offset - 12) / (size.X - 200), 0, 1) end
			if size.Y > 120 then position.y = math.clamp((point.Y.Offset - 60) / (size.Y - 120), 0, 1) end
			context.changed()
		end)
	end
	if native and native.Visible then
		context.section:Dropdown({
			Text = "Hub Button", Default = "Onyx",
			Desc = "Onyx stays visible. WindUI appears after you minimize the menu with the minus button.",
			Options = {{code = "Onyx"}, {code = "WindUI"}},
			Callback = function(mode)
				local useNative = mode == "WindUI"
				-- WindUI's EditOpenButton only updates this flag when disabling.
				window.IsOpenButtonEnabled = useNative
				native:Visible(useNative and window.Closed == true)
				screen.Enabled = not useNative
			end,
		})
	end
	context.section:Button({Text = "Reset Hub Position", Callback = function()
		position.x, position.y = 0, 0.32
		placeNative()
		reset(0, 0.32)
	end})
	return corner
end

-- The island shares WindUI's font and theme registry, but stays visible when minimized.
local function installIsland(context, wind, track)
	local env, player = context.environment, context.player
	local new, enum = wind.Creator.New, env.Enum
	local offset = env.UDim2.fromOffset
	local screen = new("ScreenGui", {
		Name = "OnyxPlayerIsland", ResetOnSpawn = false, DisplayOrder = wind.ScreenGui.DisplayOrder - 1,
		ScreenInsets = enum.ScreenInsets.CoreUISafeInsets, Parent = wind.ScreenGui.Parent,
	})
	track(function() screen:Destroy() end)
	local width, height = 250, 66
	local panel = new("Frame", {
		Name = "Player", Parent = screen, Size = offset(width, height), Active = true,
		ThemeTag = {BackgroundColor3 = "ElementBackground"},
	})
	local function round(object, radius)
		return new("UICorner", {Parent = object, CornerRadius = env.UDim.new(0, radius)})
	end
	local corner = round(panel, 18)
	new("UIStroke", {Parent = panel, Thickness = 1, Transparency = 0.86, ThemeTag = {Color = "Text"}})
	local avatar = new("ImageLabel", {
		Name = "Avatar", Parent = panel, Position = offset(11, 11), Size = offset(44, 44), BackgroundTransparency = 0,
		Image = "rbxthumb://type=AvatarHeadShot&id=" .. player.UserId .. "&w=150&h=150",
		ThemeTag = {BackgroundColor3 = "Accent"},
	})
	round(avatar, 22)
	new("UIStroke", {Parent = avatar, Thickness = 1.5, Transparency = 0.25, ThemeTag = {Color = "Primary"}})

	local metrics = new("Frame", {
		Name = "Metrics", Parent = panel, Position = offset(67, 35), Size = offset(160, 20),
		BackgroundTransparency = 1,
	})
	local function label(parent, name, text, x, y, size, bold)
		return new("TextLabel", {
			Name = name, Parent = parent, Text = text, Position = offset(x, y), Size = offset(size, 20),
			BackgroundTransparency = 1, TextXAlignment = enum.TextXAlignment.Left,
			TextSize = bold and 15 or 13, TextTruncate = enum.TextTruncate.AtEnd,
			FontFace = env.Font.new(wind.Creator.Font, bold and enum.FontWeight.SemiBold or enum.FontWeight.Medium),
			ThemeTag = {TextColor3 = "Text"}, TextTransparency = bold and 0 or 0.12,
		})
	end
	local username = label(panel, "Username", "", 67, 11, 155, true)
	local ping = label(metrics, "Ping", "-- ms", 19, 0, 62)
	local fps = label(metrics, "FPS", "-- FPS", 95, 0, 65)
	local function mark(parent, x, y, w, h, color, transparency)
		local item = new("Frame", {Parent = parent, Position = offset(x, y), Size = offset(w, h),
			ThemeTag = {BackgroundColor3 = color}, BackgroundTransparency = transparency})
		round(item, 2)
	end
	for index = 0, 2 do
		mark(metrics, 1 + 5 * index, 12 - 4 * index, 3, 4 + 4 * index, "Primary", 0)
		for col = 0, 1 do mark(panel, 228 + col * 5, 26 + index * 6, 3, 3, "Text", 0.65) end
	end
	mark(metrics, 83, 4, 1, 12, "Text", 0.75)

	local reset = bindIsland(context, wind, screen, panel, context.configuration.island, width, height)

	local stats = env.game:GetService("Stats")
	local function updatePing()
		local ok, ms = pcall(function() return stats.Network.ServerStatsItem["Data Ping"]:GetValue() end)
		if not ok or type(ms) ~= "number" then
			ok, ms = pcall(function() return player:GetNetworkPing() * 1000 end)
		end
		ping.Text = ok and type(ms) == "number" and math.round(ms) .. " ms" or "-- ms"
	end
	local frames, elapsed = 0, 0
	context.connect(context.runService.RenderStepped, function(dt)
		if not screen.Enabled then return end
		frames += 1
		elapsed += dt
		if elapsed < 1 then return end
		fps.Text = math.round(frames / elapsed) .. " FPS"
		frames, elapsed = 0, 0
		updatePing()
	end)
	context.section:Toggle({Text = "Player Island", Default = true, Callback = function(enabled)
		screen.Enabled = enabled
		reset()
		frames, elapsed = 0, 0
		if enabled then updatePing() end
	end})
	context.section:Toggle({Text = "Hide Username", Default = false,
		Desc = "Hide your name on the player island. Your avatar stays visible.",
		Callback = function(hidden)
			username.Text = hidden and "" or "@" .. player.Name
			username.Visible = not hidden
			metrics.Position = offset(67, hidden and (height - 20) / 2 or 35)
		end})
	context.section:Button({Text = "Reset Island Position", Callback = function()
		reset(0.5, 0)
	end})
	return corner
end

local function installMain(context, wind, window)
	local env = context.environment
	local tab = window:Tab({Title = "Main", Icon = "house", CustomEmptyPage = {Icon = false}})
	local content = tab.UIElements.ContainerFrame
	local canvas = tab.UIElements.ContainerFrameCanvas
	-- WindUI shares this panel across tabs. Only Main should expose the full image.
	local panel = window.UIElements.MainBar.Background
	local original = panel.Visible
	local function updatePanel()
		panel.Visible = original and not canvas.Visible
	end
	context.connect(canvas:GetPropertyChangedSignal("Visible"), updatePanel)
	updatePanel()

	content.UIListLayout.Padding = env.UDim.new(0, 14)
	local function line(order, text, size, weight)
		wind.Creator.New("TextLabel", {
			Name = "Overview" .. order, Parent = content, LayoutOrder = order,
			Size = env.UDim2.new(1, 0, 0, 0), AutomaticSize = env.Enum.AutomaticSize.Y,
			BackgroundTransparency = 1, RichText = true, TextWrapped = true,
			Text = text, TextSize = size, TextXAlignment = env.Enum.TextXAlignment.Left,
			FontFace = env.Font.new(wind.Creator.Font, weight), TextStrokeTransparency = 0.65,
			ThemeTag = {TextColor3 = "Text", TextStrokeColor3 = "Background"},
		})
	end
	line(1, "Winter Farm", 26, env.Enum.FontWeight.Bold)
	line(2, "Murder Mystery 2", 16, env.Enum.FontWeight.Medium)
	local sections = {
		{"Player", "Adjust movement, jump height and keybinds."},
		{"Autofarm", "Manage coin collection, role farming and boxes."},
	}
	for index, section in ipairs(sections) do
		line(index + 2, "<b>" .. section[1] .. "</b>  " .. section[2], 15, env.Enum.FontWeight.Regular)
	end
end

local function start(host, game, wind, diagnostics)
	local environment = createEnvironment(host, game, diagnostics)
	local players = game:GetService("Players")
	local http = game:GetService("HttpService")
	local settings = loadSettings(environment, http)
	local themes = wind:GetThemes()
	local theme = settings.ctrl["Interface/Theme"]
	if not themes[theme] then theme = "Dark" end
	local connections, stops, bindings = {}, {}, {}
	local window = wind:CreateWindow({
		Title = "Winter Farm", Author = "Murder Mystery 2", Icon = "gem", NewElements = true,
		Theme = theme,
		-- WindUI creates the ImageLabel needed by SetBackgroundImage only when Background is supplied.
		Background = "",
		BackgroundImageTransparency = 0.5,
		ToggleKey = environment.Enum.KeyCode.LeftControl,
		OpenButton = {Title = "Winter Farm", Enabled = true, OnlyMobile = false, Draggable = true},
	})
	local closed = false
	local function alive() return not closed and not window.Destroyed end
	local function connect(signal, callback)
		local connection = signal:Connect(callback)
		if alive() then table.insert(connections, connection) else connection:Disconnect() end
		return connection
	end
	local function track(stop)
		if stop then table.insert(stops, stop) end
	end
	local canSave = environment.writefile ~= nil and environment.readfile ~= nil
	local previous, mounted
	local function save()
		for _, sync in bindings do sync() end
		local encoded = http:JSONEncode(settings)
		if previous ~= encoded then
			environment.writefile("OnyxWindUI.json", encoded)
			previous = encoded
		end
	end
	local queued = false
	local function flush()
		if not mounted or not canSave then return end
		local ok, reason = pcall(save)
		if ok then
			diagnostics.saveError = nil
		else
			if not diagnostics.saveError and alive() then
				wind:Notify({Title = "Settings", Content = "Unable to save OnyxWindUI.json."})
			end
			diagnostics.saveError = tostring(reason)
		end
	end
	local function changed()
		if not mounted or queued or not canSave then return end
		queued = true
		environment.task.delay(0.2, function()
			queued = false
			if alive() then flush() end
		end)
	end
	local function shutdown()
		if closed then return end
		closed = true
		flush()
		for _, connection in connections do pcall(function() connection:Disconnect() end) end
		for index = #stops, 1, -1 do pcall(stops[index]) end
	end
	window:OnDestroy(shutdown)
	local function mount()
		local common = {
			environment = environment, configuration = settings, defaults = settings,
			players = players, player = players.LocalPlayer, http = http, bindings = bindings,
			inputService = game:GetService("UserInputService"), runService = game:GetService("RunService"),
			workspace = game:GetService("Workspace"), storage = game:GetService("ReplicatedStorage"),
			isAlive = alive, connect = connect, changed = changed,
			window = {Notify = function(_, options)
				if alive() then wind:Notify({Title = options.Title, Content = options.Text or "", Duration = options.Duration or 3}) end
			end},
		}
		common.roles = RoleData.create(common)
		local function tab(title, icon)
			local context = table.clone(common)
			context.section = makeControls(window:Tab({Title = title, Icon = icon}), context)
			return context
		end
		installMain(common, wind, window)
		local player = tab("Player", "user-round")
		local farm = tab("Autofarm", "coins")
		local performance = tab("Performance", "gauge")
		local preferences = tab("Settings", "settings")

		-- Keep the Interface keys used by previous builds when moving controls to Settings.
		local controls = preferences.section
		local options = {}
		for name in themes do table.insert(options, {code = name}) end
		table.sort(options, function(a, b) return a.code < b.code end)
		controls:Header("Interface")
		controls:Dropdown({Text = "Theme", Options = options, Default = theme,
			Callback = function(name) wind:SetTheme(name) end})
		controls:Slider({Text = "Menu Scale", Suffix = " (%)", Min = 70, Max = 120, Default = 100,
			Callback = function(percent) window:SetUIScale(percent / 100) end})
		controls:Dropdown({Text = "Background Image", Default = "",
			Options = {
				{code = "", label = "None"},
				{code = "rbxassetid://104646719058628", label = "Anime Background 1"},
				{code = "rbxassetid://131967193737354", label = "Cat Background"},
				{code = "rbxassetid://119220784271935", label = "Anime Background 2"},
				{code = "rbxassetid://102598254904058", label = "Anime Background 3"},
			},
			Callback = function(image) window:SetBackgroundImage(image) end})
		local opacityOptions = {}
		for percent = 10, 100, 10 do
			table.insert(opacityOptions, {code = percent, label = percent .. "%"})
		end
		controls:Dropdown({Text = "Image Opacity", Default = 50, Options = opacityOptions,
			Callback = function(percent) window:SetBackgroundImageTransparency(1 - percent / 100) end})
		controls:Dropdown({Text = "Background Transparency", Default = 0,
			Options = {{code = 0, label = "Opaque"}, {code = 0.1, label = "10%"},
				{code = 0.2, label = "20%"}, {code = 0.3, label = "30%"}, {code = 0.4, label = "40%"}},
			Callback = function(value) window:SetBackgroundTransparency(value) end})
		local playerCorner = installIsland(preferences, wind, track)

		controls:Header("Hub")
		local hubCorner = installHubIsland(preferences, wind, window, track)
		controls:Dropdown({Text = "Onyx Island Style", Default = "Rounded",
			Options = {{code = "Rounded"}, {code = "Pill"}, {code = "Square"}},
			Callback = function(style)
				local function radius(rounded)
					return environment.UDim.new(0, style == "Pill" and 100 or style == "Square" and 4 or rounded)
				end
				playerCorner.CornerRadius, hubCorner.CornerRadius = radius(18), radius(16)
			end})
		controls:Dropdown({Text = "Menu Key", Default = "LeftControl",
			Options = {{code = "LeftControl", label = "Left Ctrl"}, {code = "RightControl", label = "Right Ctrl"},
				{code = "RightShift", label = "Right Shift"}, {code = "Insert"}, {code = "F4"}, {code = "F8"}},
			Callback = function(name) window:SetToggleKey(environment.Enum.KeyCode[name]) end})
		controls:Button({Text = "Center Menu", Callback = function() window:SetToTheCenter() end})

		InputBindings.install(environment)
		player.bindRender = function(name, priority, callback)
			player.runService:BindToRenderStep(name, priority, callback)
			track(function() player.runService:UnbindFromRenderStep(name) end)
		end
		player.section:Header("General")
		track(Appearance.installXray(player))
		player.section:Header("Movement")
		track(Movement.installNoclip(player))
		track(Movement.installCameraNoclip(player))
		Movement.install(player)
		track(Movement.installAntiCoin(player))
		Movement.installBombJump(player)
		track(Movement.installFly(player))
		track(Movement.installSpinAndBhop(player))
		track(Movement.installInvisibility(player))
		player.section:Header("Speed & Jump")
		track(Movement.installSpeed(player))
		track(Movement.installGlitch(player))
		track(Movement.installGravity(player))
		track(Movement.installWallHop(player))
		local _, stopAntiAim = AntiAim.install(player)
		track(stopAntiAim)

		farm.collection = game:GetService("CollectionService")
		farm.guiService = game:GetService("GuiService")
		farm.coreGui = game:GetService("CoreGui")
		farm.teleport = game:GetService("TeleportService")
		farm.drops = watchDrops(farm)
		local _, _, api, stopFarm = FarmRuntime.install(farm)
		track(stopFarm)
		FarmRuntime.controls(farm, api)
		local role, stopRole = RoleFarm.install(farm)
		track(stopRole)
		RoleFarm.controls(farm, role)
		local boxes, stopBoxes = BoxFarm.install(farm)
		track(stopBoxes)
		BoxFarm.controls(farm, boxes)
		local _, stopWebhook = FarmRuntime.Webhook.install(farm)
		track(stopWebhook)
		local _, stopTrade = TradeValues.install(farm)
		track(stopTrade)

		performance.lighting = game:GetService("Lighting")
		track(Optimizer.install(performance))
		window:SelectTab(1)
	end
	local ok, err = xpcall(mount, debug.traceback)
	if not ok then
		shutdown()
		pcall(function() window:Destroy() end)
		error(err, 0)
	end
	mounted = true
	if canSave then
		connect(players.LocalPlayer.OnTeleport, flush)
		connect(players.PlayerRemoving, function(player)
			if player == players.LocalPlayer then flush() end
		end)
		flush()
		environment.task.spawn(function()
			while alive() do
				environment.task.wait(2)
				if alive() then flush() end
			end
		end)
	else
		diagnostics.saveError = "File access unavailable"
		wind:Notify({Title = "Settings", Content = "File access unavailable. Changes apply to this session only."})
	end
	return window
end

if game then
	local host = getfenv()
	local shared = type(host.getgenv) == "function" and host.getgenv() or host
	local diagnostics = {errors = {}, blocked = {}}
	shared.PulseOfflineDiagnostics = diagnostics
	local ok, result = xpcall(function()
		return start(host, game, loadWindUI(host, game), diagnostics)
	end, debug.traceback)
	if not ok then
		table.insert(diagnostics.errors, result)
		warn("[Onyx WindUI] " .. tostring(result))
	end
	return diagnostics
end

return {start = start, loadWindUI = loadWindUI}
