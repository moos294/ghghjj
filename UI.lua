--!nocheck
--[[============================================================================
	OrigamiUI v6 · 单文件 UI 框架

	设计原则（对应你提的每一条要求）：
	1. 全部动画走 TweenService，脚本里没有任何 RunService 逐帧循环
	   → 不与帧率挂钩，30fps 的手机和 60fps 的电脑表现完全一致，不会随机抖动
	2. 面板与小方块都能拖，且多指触控有「归属判定」：谁按下谁拥有，
	   第二根手指按在标题栏 / 小方块上会被直接忽略，绝对不会跳位置
	3. 图片双源：先试仓库 bg.jpg（下载→写文件→转自定义资源），
	   失败再退 Roblox 已上传资源 rbxassetid://76679786933932
	4. 对外同时暴露 WindUI / Rayfield / Orion 三套接口名，
	   别家脚本直接接上来就能跑，不需要改写法
	5. 只用 Roblox 原生 API；执行器没有 writefile/getcustomasset 也不会报错
============================================================================]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local CoreGui = game:GetService("CoreGui")

-- ======================== 配置 ========================
local CONFIG = {
	Title = "OrigamiUI",
	Subtitle = "v6 · universal interface",

	PanelWidth = 470,
	PanelHeight = 326,
	CornerRadius = 17,
	TabBarWidth = 118,
	HeaderHeight = 46,
	FooterHeight = 24,

	OpenTime = 0.26,
	CloseTime = 0.2,
	HoverTime = 0.14,

	StartVisible = true,
	CloseKey = Enum.KeyCode.RightControl,

	-- 特效开关（都是 TweenService，不是逐帧计算）
	FxSheen = true,
	FxBreath = true,
	FxMiniSpin = true,

	-- 背景图透明度（越小越清楚）
	BgImageTransparency = 0.34,
	-- 图片加载超时（秒）
	ImageTimeout = 3.5,
}

local COLOR = {
	Panel = Color3.fromRGB(17, 18, 24),
	PanelSoft = Color3.fromRGB(26, 28, 36),
	Row = Color3.fromRGB(255, 255, 255),
	Sunken = Color3.fromRGB(11, 12, 16),
	Stroke = Color3.fromRGB(255, 255, 255),
	Text = Color3.fromRGB(238, 240, 246),
	TextDim = Color3.fromRGB(150, 156, 172),
	Accent = Color3.fromRGB(124, 92, 255),
	Accent2 = Color3.fromRGB(61, 214, 245),
	Danger = Color3.fromRGB(255, 92, 110),
}

-- ======================== 小工具 ========================
local function tween(obj, duration, props, style, dir)
	local tw = TweenService:Create(
		obj,
		TweenInfo.new(duration or 0.2, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out),
		props
	)
	tw:Play()
	return tw
end

local function corner(obj, radius)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 8)
	c.Parent = obj
	return c
end

local function stroke(obj, color, transparency, thickness)
	local s = Instance.new("UIStroke")
	s.Color = color or COLOR.Stroke
	s.Transparency = transparency or 0.9
	s.Thickness = thickness or 1
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = obj
	return s
end

local function new(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props or {}) do
		o[k] = v
	end
	if parent then
		o.Parent = parent
	end
	return o
end

local function accentSequence()
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, COLOR.Accent),
		ColorSequenceKeypoint.new(0.55, COLOR.Accent2),
		ColorSequenceKeypoint.new(1, COLOR.Accent),
	})
end

-- ======================== 图片：仓库优先 → Roblox 资源 ========================
local IMAGES = {
	RepoRaw = "https://raw.githubusercontent.com/moos294/ghghjj/main/bg.jpg",
	RepoCDN = "https://cdn.jsdelivr.net/gh/moos294/ghghjj@main/bg.jpg",
	Asset = "rbxassetid://76679786933932",
	Fallback = "rbxasset://b33a43199a0a3f7d776cac641182db83/bg.jpg",

	Downloaded = nil,
	Error = nil,
	Applied = { panel = "pending", mini = "pending" },
}

local function safeGlobal(name)
	local ok, v = pcall(function()
		return rawget(_G, name)
	end)
	if ok then
		return v
	end
	return nil
end

local function httpGet(url)
	local fns = { safeGlobal("HttpGet"), safeGlobal("httpget") }

	pcall(function()
		if type(game.HttpGet) == "function" then
			table.insert(fns, game.HttpGet)
		end
	end)

	for _, fn in ipairs(fns) do
		if type(fn) == "function" then
			local ok, res = pcall(fn, url)
			if ok and type(res) == "string" and #res > 512 then
				return res
			end
		end
	end

	local okReq, res = pcall(function()
		return game:HttpGet(url)
	end)
	if okReq and type(res) == "string" and #res > 512 then
		return res
	end

	return nil
end

local function looksLikeImage(data)
	if type(data) ~= "string" or #data < 512 then
		return false
	end
	local b1, b2, b3, b4 = string.byte(data, 1, 4)
	if b1 == 255 and b2 == 216 then
		return true
	end
	if b1 == 137 and b2 == 80 and b3 == 78 and b4 == 71 then
		return true
	end
	if b1 == 71 and b2 == 73 and b3 == 70 then
		return true
	end
	if b1 == 82 and b2 == 73 and b3 == 70 and b4 == 70 then
		return true
	end
	return false
end

local function toCustomAsset(data, name)
	local writeFn = safeGlobal("writefile") or safeGlobal("write_file")
	local assetFn = safeGlobal("getcustomasset")

	if type(writeFn) ~= "function" or type(assetFn) ~= "function" then
		return nil, "执行器缺少 writefile / getcustomasset"
	end

	local okWrite, errWrite = pcall(writeFn, name, data)
	if not okWrite then
		return nil, "writefile 失败: " .. tostring(errWrite)
	end

	for _, path in ipairs({ name, "/" .. name, (name:gsub("^/+", "")) }) do
		local okAsset, res = pcall(assetFn, path)
		if okAsset and type(res) == "string" and res ~= "" then
			return res
		end
	end

	return nil, "getcustomasset 失败"
end

local function fetchRepoImage()
	if IMAGES.Downloaded then
		return IMAGES.Downloaded
	end

	for _, url in ipairs({ IMAGES.RepoRaw, IMAGES.RepoCDN }) do
		local data = httpGet(url)
		if data and looksLikeImage(data) then
			local asset, err = toCustomAsset(data, "origami_bg_v6.jpg")
			if asset then
				IMAGES.Downloaded = asset
				IMAGES.Error = nil
				return asset
			end
			IMAGES.Error = err
		elseif data then
			IMAGES.Error = "返回内容不是图片（可能 404 / HTML）"
		else
			IMAGES.Error = "HttpGet 不可用或下载失败"
		end
	end

	return nil
end

-- 依次试链上的图；用 IsLoaded 确认「真的显示出来了」才停
local function applyImageChain(label, chain, tag)
	if not label then
		return
	end

	local index = 1
	local function tryNext()
		if index > #chain or not label.Parent then
			return
		end

		local url = chain[index]
		index = index + 1
		label.Image = url

		task.spawn(function()
			local waited = 0
			while waited < CONFIG.ImageTimeout do
				task.wait(0.25)
				waited = waited + 0.25
				if not label.Parent or label.Image ~= url then
					return
				end
				local ok, loaded = pcall(function()
					return label.IsLoaded
				end)
				if ok and loaded then
					IMAGES.Applied[tag] = url
					return
				end
			end
			if label.Parent and label.Image == url then
				tryNext()
			end
		end)
	end

	tryNext()
end

local function resolveImages(panelLabel, miniLabel)
	local repo = fetchRepoImage()
	local chain = { IMAGES.Asset, IMAGES.Fallback }
	if repo then
		chain = { repo, IMAGES.Asset, IMAGES.Fallback }
	end

	if panelLabel then
		applyImageChain(panelLabel, chain, "panel")
	end
	if miniLabel then
		applyImageChain(miniLabel, chain, "mini")
	end
end

-- ======================== 根 GUI ========================
local gui = Instance.new("ScreenGui")
gui.Name = "OrigamiUI_v6"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 999999
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local mountedOk, mountedErr = pcall(function()
	gui.Parent = CoreGui
end)
if not mountedOk or not gui.Parent then
	pcall(function()
		gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui", 5)
	end)
end
if not gui.Parent then
	warn("[OrigamiUI] 挂载失败: " .. tostring(mountedErr))
	return nil
end

local viewport = workspace.CurrentCamera.ViewportSize

local function computeBaseScale()
	local vp = workspace.CurrentCamera.ViewportSize
	return math.clamp(math.min(
		1,
		(vp.X - 36) / CONFIG.PanelWidth,
		(vp.Y - 36) / CONFIG.PanelHeight
	), 0.5, 1)
end

local BASE_SCALE = computeBaseScale()

-- ======================== 面板 ========================
local panel = new("CanvasGroup", {
	Name = "Panel",
	Size = UDim2.fromOffset(CONFIG.PanelWidth, CONFIG.PanelHeight),
	Position = UDim2.fromOffset(
		math.floor((viewport.X - CONFIG.PanelWidth) / 2),
		math.floor((viewport.Y - CONFIG.PanelHeight) / 2)
	),
	BackgroundColor3 = COLOR.Panel,
	BackgroundTransparency = 0.04,
	BorderSizePixel = 0,
	ClipsDescendants = true,
	GroupTransparency = 1,
	Visible = false,
	ZIndex = 10,
	Parent = gui,
})
corner(panel, CONFIG.CornerRadius)

local panelScale = new("UIScale", { Scale = BASE_SCALE }, panel)

-- 背景图（你的图，轻微透明）
local bgImage = new("ImageLabel", {
	Name = "Bg",
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Image = IMAGES.Asset,
	ScaleType = Enum.ScaleType.Crop,
	ImageTransparency = CONFIG.BgImageTransparency,
	ZIndex = 1,
}, panel)
corner(bgImage, CONFIG.CornerRadius)

-- 压暗层：保证浅色图上也看得清文字
local bgScrim = new("Frame", {
	Name = "Scrim",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.fromRGB(8, 9, 13),
	BackgroundTransparency = 0.62,
	BorderSizePixel = 0,
	ZIndex = 2,
}, panel)
corner(bgScrim, CONFIG.CornerRadius)

new("UIGradient", {
	Rotation = 90,
	Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(0.55, 0.55),
		NumberSequenceKeypoint.new(1, 0.8),
	}),
}, bgScrim)

-- 外发光 + 细描边
local glow = new("Frame", {
	Name = "Glow",
	Size = UDim2.new(1, -2, 1, -2),
	Position = UDim2.fromOffset(1, 1),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ZIndex = 9,
}, panel)
corner(glow, CONFIG.CornerRadius)
local glowStroke = stroke(glow, COLOR.Accent, 0.86, 2)
new("UIGradient", { Color = accentSequence(), Rotation = 135 }, glowStroke)

local panelStroke = stroke(panel, COLOR.Stroke, 0.88, 1)

local function refreshPanelGradient()
	local g = panel:FindFirstChild("PanelGrad")
	if not g then
		g = new("UIGradient", { Name = "PanelGrad", Color = accentSequence(), Rotation = 135 }, panelStroke.Parent)
	end
end
local borderGrad = new("UIGradient", {
	Name = "BorderGrad",
	Color = accentSequence(),
	Rotation = 135,
}, panelStroke)
refreshPanelGradient = function()
	borderGrad.Color = accentSequence()
end

-- 顶栏
local header = new("Frame", {
	Name = "Header",
	Size = UDim2.new(1, 0, 0, CONFIG.HeaderHeight),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ZIndex = 4,
}, panel)

local logo = new("Frame", {
	Name = "Logo",
	Position = UDim2.fromOffset(14, 15),
	Size = UDim2.fromOffset(16, 16),
	BackgroundColor3 = COLOR.Accent,
	BorderSizePixel = 0,
	ZIndex = 5,
}, header)
corner(logo, 5)
new("UIGradient", { Color = accentSequence(), Rotation = 45 }, logo)

local titleLabel = new("TextLabel", {
	Name = "Title",
	Position = UDim2.fromOffset(40, 8),
	Size = UDim2.new(1, -160, 0, 18),
	BackgroundTransparency = 1,
	Font = Enum.Font.GothamBold,
	Text = CONFIG.Title,
	TextSize = 14,
	TextColor3 = COLOR.Text,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextTruncate = Enum.TextTruncate.AtEnd,
	ZIndex = 5,
}, header)

local subtitleLabel = new("TextLabel", {
	Name = "Subtitle",
	Position = UDim2.fromOffset(40, 25),
	Size = UDim2.new(1, -160, 0, 14),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	Text = CONFIG.Subtitle,
	TextSize = 10,
	TextColor3 = COLOR.TextDim,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextTruncate = Enum.TextTruncate.AtEnd,
	ZIndex = 5,
}, header)

-- 顶栏扫光（TweenService 循环，不占逐帧计算）
local sheen = new("Frame", {
	Name = "Sheen",
	Position = UDim2.fromOffset(-140, 0),
	Size = UDim2.fromOffset(140, CONFIG.HeaderHeight),
	BackgroundColor3 = Color3.fromRGB(255, 255, 255),
	BackgroundTransparency = 0.94,
	BorderSizePixel = 0,
	ZIndex = 4,
	Visible = CONFIG.FxSheen,
}, header)

new("UIGradient", {
	Rotation = 0,
	Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.5, 0.45),
		NumberSequenceKeypoint.new(1, 1),
	}),
}, sheen)

-- 顶栏按钮
local function makeHeaderButton(symbol, color, order)
	local btn = new("TextButton", {
		Name = "Hdr" .. symbol,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12 - (order - 1) * 30, 0, 13),
		Size = UDim2.fromOffset(24, 24),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = Enum.Font.GothamBold,
		Text = symbol,
		TextSize = 14,
		TextColor3 = COLOR.TextDim,
		ZIndex = 7,
	}, header)
	corner(btn, 7)
	btn.MouseEnter:Connect(function()
		tween(btn, 0.14, { BackgroundTransparency = 0.9 }, Enum.EasingStyle.Quad)
		tween(btn, 0.14, { TextColor3 = color }, Enum.EasingStyle.Quad)
	end)
	btn.MouseLeave:Connect(function()
		tween(btn, 0.14, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
		tween(btn, 0.14, { TextColor3 = COLOR.TextDim }, Enum.EasingStyle.Quad)
	end)
	return btn
end

local closeBtn = makeHeaderButton("✕", COLOR.Danger, 1)
local minBtn = makeHeaderButton("－", COLOR.Accent2, 2)

-- 主体：左侧标签栏 + 右侧内容
local tabHost = new("Frame", {
	Name = "TabHost",
	Position = UDim2.fromOffset(12, CONFIG.HeaderHeight + 2),
	Size = UDim2.new(0, CONFIG.TabBarWidth, 1, -(CONFIG.HeaderHeight + CONFIG.FooterHeight + 8)),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ZIndex = 4,
}, panel)

new("UIListLayout", {
	Padding = UDim.new(0, 5),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, tabHost)

local contentHost = new("Frame", {
	Name = "ContentHost",
	Position = UDim2.fromOffset(12 + CONFIG.TabBarWidth + 10, CONFIG.HeaderHeight + 2),
	Size = UDim2.new(1, -(12 + CONFIG.TabBarWidth + 10 + 12), 1, -(CONFIG.HeaderHeight + CONFIG.FooterHeight + 8)),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ClipsDescendants = false,
	ZIndex = 4,
}, panel)

-- 底部
local footer = new("Frame", {
	Name = "Footer",
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.new(0, 0, 1, 0),
	Size = UDim2.new(1, 0, 0, CONFIG.FooterHeight),
	BackgroundColor3 = Color3.fromRGB(0, 0, 0),
	BackgroundTransparency = 0.75,
	BorderSizePixel = 0,
	ZIndex = 4,
}, panel)

local footerText = new("TextLabel", {
	Position = UDim2.fromOffset(14, 0),
	Size = UDim2.new(1, -28, 1, 0),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	Text = "拖动顶栏移动 · 长按无障碍 · TweenService 驱动，无逐帧循环",
	TextSize = 10,
	TextColor3 = COLOR.TextDim,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextTruncate = Enum.TextTruncate.AtEnd,
	ZIndex = 5,
}, footer)

-- ======================== 小方块（最小化） ========================
local MINI_SIZE = 62

local miniBtn = new("TextButton", {
	Name = "Mini",
	Size = UDim2.fromOffset(MINI_SIZE, MINI_SIZE),
	BackgroundColor3 = COLOR.Panel,
	BackgroundTransparency = 0,
	BorderSizePixel = 0,
	AutoButtonColor = false,
	Text = "",
	Visible = false,
	ZIndex = 20,
	Parent = gui,
})
corner(miniBtn, 14)

local miniScale = new("UIScale", { Scale = 1 }, miniBtn)

local miniImage = new("ImageLabel", {
	Name = "Icon",
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Image = IMAGES.Asset,
	ScaleType = Enum.ScaleType.Crop,
	ImageTransparency = 0,
	ZIndex = 21,
}, miniBtn)
corner(miniImage, 14)

local miniStroke = stroke(miniBtn, COLOR.Accent, 0.25, 1.5)
local miniGrad = new("UIGradient", { Name = "MiniGrad", Color = accentSequence(), Rotation = 0 }, miniStroke)

-- ======================== 关闭后的小恢复点 ========================
local chip = new("TextButton", {
	Name = "Chip",
	Size = UDim2.fromOffset(30, 30),
	Position = UDim2.new(1, -44, 1, -44),
	BackgroundColor3 = COLOR.Panel,
	BackgroundTransparency = 0.15,
	BorderSizePixel = 0,
	AutoButtonColor = false,
	Text = "",
	Visible = false,
	ZIndex = 20,
	Parent = gui,
})
corner(chip, 10)
local chipIcon = new("ImageLabel", {
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Image = IMAGES.Asset,
	ScaleType = Enum.ScaleType.Crop,
	ImageTransparency = 0.15,
	ZIndex = 21,
}, chip)
corner(chipIcon, 10)
stroke(chip, COLOR.Accent, 0.55, 1)

-- ======================== 拖动（多指归属，绝不抽搐） ========================
-- 关键点：谁按下谁拥有；owner 被占用时，其它手指按下直接被忽略
-- target = 触摸判定区；MoveTarget = 真正被移动的对象（默认等于 target）
-- 例如：判定区是顶栏 header，但被移动的是整块 panel
local function bindDrag(target, opts)
	opts = opts or {}
	local moveObj = opts.MoveTarget or target

	local owner = nil
	local pressPos = nil
	local startX, startY = 0, 0
	local moved = 0

	local function inside(pos)
		local ap, as = target.AbsolutePosition, target.AbsoluteSize
		return pos.X >= ap.X and pos.X <= ap.X + as.X and pos.Y >= ap.Y and pos.Y <= ap.Y + as.Y
	end

	UserInputService.InputBegan:Connect(function(input)
		if owner or target.Visible ~= true then
			return
		end
		local t = input.UserInputType
		if t ~= Enum.UserInputType.MouseButton1 and t ~= Enum.UserInputType.Touch then
			return
		end
		if not inside(input.Position) then
			return
		end
		if opts.IsBlocked and opts.IsBlocked(input.Position) then
			return
		end

		owner = input
		pressPos = input.Position
		startX = moveObj.Position.X.Offset
		startY = moveObj.Position.Y.Offset
		moved = 0

		if opts.OnGrab then
			opts.OnGrab()
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if not owner or input ~= owner then
			return
		end
		local dx = input.Position.X - pressPos.X
		local dy = input.Position.Y - pressPos.Y
		moved = math.max(moved, math.abs(dx) + math.abs(dy))

		local vp = workspace.CurrentCamera.ViewportSize
		local as = moveObj.AbsoluteSize
		local nx = math.clamp(startX + dx, 0, math.max(0, vp.X - as.X))
		local ny = math.clamp(startY + dy, 0, math.max(0, vp.Y - as.Y))
		moveObj.Position = UDim2.fromOffset(nx, ny)
	end)

	UserInputService.InputEnded:Connect(function(input)
		if not owner or input ~= owner then
			return
		end
		owner = nil
		if opts.OnRelease then
			opts.OnRelease(moved)
		end
		if opts.OnTap and moved <= (opts.TapSlop or 6) then
			pcall(opts.OnTap)
		end
	end)

	return {
		IsDragging = function()
			return owner ~= nil
		end,
		Cancel = function()
			owner = nil
		end,
	}
end

-- ======================== 开关窗 ========================
local state = "closed"
local initialized = false

local function setPanelPos(x, y)
	panel.Position = UDim2.fromOffset(x, y)
end

local function openWindow()
	if state == "open" then
		return
	end
	state = "open"
	chip.Visible = false
	miniBtn.Visible = false
	panel.Visible = true
	panel.GroupTransparency = 1
	panelScale.Scale = BASE_SCALE * 0.94

	tween(panel, CONFIG.OpenTime, { GroupTransparency = 0 }, Enum.EasingStyle.Quint)
	tween(panelScale, CONFIG.OpenTime, { Scale = BASE_SCALE }, Enum.EasingStyle.Back)
end

local function minimizeWindow()
	if state ~= "open" then
		return
	end
	state = "mini"

	local as = panel.AbsoluteSize
	local x = math.clamp(panel.Position.X.Offset, 0, math.max(0, workspace.CurrentCamera.ViewportSize.X - MINI_SIZE))
	local y = math.clamp(panel.Position.Y.Offset, 0, math.max(0, workspace.CurrentCamera.ViewportSize.Y - MINI_SIZE))

	local tw = tween(panelScale, 0.18, { Scale = BASE_SCALE * 0.86 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	tween(panel, 0.18, { GroupTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

	tw.Completed:Once(function()
		if state ~= "mini" then
			return
		end
		panel.Visible = false
		miniBtn.Position = UDim2.fromOffset(x, y)
		miniBtn.Visible = true
		miniScale.Scale = 0.55
		tween(miniScale, 0.3, { Scale = 1 }, Enum.EasingStyle.Back)
		if as then
			-- 用于日志/调试：记录收起时面板尺寸
			panel:SetAttribute("LastSize", Vector2.new(as.X, as.Y))
		end
	end)
end

local function restoreFromMini()
	if state ~= "mini" then
		return
	end
	state = "open"

	local x = math.clamp(miniBtn.Position.X.Offset, 0, math.max(0, workspace.CurrentCamera.ViewportSize.X - CONFIG.PanelWidth))
	local y = math.clamp(miniBtn.Position.Y.Offset, 0, math.max(0, workspace.CurrentCamera.ViewportSize.Y - CONFIG.PanelHeight))
	setPanelPos(x, y)

	miniBtn.Visible = false
	panel.Visible = true
	panel.GroupTransparency = 1
	panelScale.Scale = BASE_SCALE * 0.9

	tween(panel, CONFIG.OpenTime, { GroupTransparency = 0 }, Enum.EasingStyle.Quint)
	tween(panelScale, CONFIG.OpenTime, { Scale = BASE_SCALE }, Enum.EasingStyle.Back)
end

local function closeWindow()
	if state == "closed" then
		return
	end
	local prev = state
	state = "closed"

	tween(panelScale, CONFIG.CloseTime, { Scale = BASE_SCALE * 0.9 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	local tw = tween(panel, CONFIG.CloseTime, { GroupTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

	tw.Completed:Once(function()
		if state ~= "closed" then
			return
		end
		panel.Visible = false
		miniBtn.Visible = false
		chip.Visible = true
		local cs = chip:FindFirstChildOfClass("UIScale")
		if not cs then
			cs = new("UIScale", { Scale = 0.6 }, chip)
			tween(cs, 0.24, { Scale = 1 }, Enum.EasingStyle.Back)
		else
			cs.Scale = 0.6
			tween(cs, 0.24, { Scale = 1 }, Enum.EasingStyle.Back)
		end
		panelScale.Scale = BASE_SCALE
		if prev == "mini" then
			miniBtn.Visible = false
		end
	end)
end

-- 拖动绑定：顶栏整条可拖，但要避开右上角两个按钮
local headerButtons = { closeBtn, minBtn }

local function inHeaderButton(pos)
	for _, b in ipairs(headerButtons) do
		local ap, as = b.AbsolutePosition, b.AbsoluteSize
		if pos.X >= ap.X - 2 and pos.X <= ap.X + as.X + 2 and pos.Y >= ap.Y - 2 and pos.Y <= ap.Y + as.Y + 2 then
			return true
		end
	end
	return false
end

bindDrag(header, {
	IsBlocked = inHeaderButton,
	MoveTarget = panel,
})

bindDrag(miniBtn, {
	OnTap = function()
		restoreFromMini()
	end,
	TapSlop = 6,
})

chip.MouseButton1Click:Connect(function()
	openWindow()
end)

closeBtn.MouseButton1Click:Connect(function()
	closeWindow()
end)

minBtn.MouseButton1Click:Connect(function()
	minimizeWindow()
end)

-- ======================== 特效循环（全部 TweenService） ========================
local function loopSheen()
	if not CONFIG.FxSheen then
		return
	end
	local function run()
		if not panel.Visible then
			task.delay(0.5, run)
			return
		end
		sheen.Position = UDim2.fromOffset(-140, 0)
		local tw = TweenService:Create(
			sheen,
			TweenInfo.new(3.6, Enum.EasingStyle.Linear),
			{ Position = UDim2.fromOffset(CONFIG.PanelWidth, 0) }
		)
		tw.Completed:Once(function()
			task.delay(0.4, run)
		end)
		tw:Play()
	end
	run()
end

local function loopMiniSpin()
	if not CONFIG.FxMiniSpin then
		return
	end
	local function run()
		if not miniBtn.Visible then
			task.delay(0.6, run)
			return
		end
		miniGrad.Rotation = 0
		local tw = TweenService:Create(miniGrad, TweenInfo.new(5.5, Enum.EasingStyle.Linear), { Rotation = 360 })
		tw.Completed:Once(function()
			task.delay(0.1, run)
		end)
		tw:Play()
	end
	run()
end

local function loopMiniBreath()
	if not CONFIG.FxBreath then
		return
	end
	local function run(up)
		if not miniBtn.Visible then
			task.delay(0.8, function()
				run(true)
			end)
			return
		end
		local target = up and 1.06 or 1
		local tw = TweenService:Create(
			miniScale,
			TweenInfo.new(up and 1.6 or 1.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
			{ Scale = target }
		)
		tw.Completed:Once(function()
			run(not up)
		end)
		tw:Play()
	end
	run(true)
end

-- 视口变化时重算缩放（事件驱动，不是逐帧）
workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
	BASE_SCALE = computeBaseScale()
	if state == "open" then
		panelScale.Scale = BASE_SCALE
		local vp = workspace.CurrentCamera.ViewportSize
		local as = panel.AbsoluteSize
		panel.Position = UDim2.fromOffset(
			math.clamp(panel.Position.X.Offset, 0, math.max(0, vp.X - as.X)),
			math.clamp(panel.Position.Y.Offset, 0, math.max(0, vp.Y - as.Y))
		)
	end
end)

-- ======================== 页签系统 ========================
local tabs = {}
local activeTab = nil
local activeMenu = nil

local function closeMenu()
	if not activeMenu then
		return
	end
	local m = activeMenu
	activeMenu = nil
	local tw = tween(m, 0.14, { GroupTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	tw.Completed:Once(function()
		m.Visible = false
	end)
end

local function hookHover(row, rowStroke)
	if not rowStroke then
		return
	end
	row.MouseEnter:Connect(function()
		tween(row, 0.1, { BackgroundTransparency = 0.94 }, Enum.EasingStyle.Quad)
		tween(rowStroke, 0.1, { Transparency = 0.9 }, Enum.EasingStyle.Quad)
	end)
	row.MouseLeave:Connect(function()
		tween(row, 0.1, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
		tween(rowStroke, 0.1, { Transparency = 1 }, Enum.EasingStyle.Quad)
	end)
end

local function addRow(tabObj, height, interactive)
	tabObj.RowCount = tabObj.RowCount + 1

	local row = new("Frame", {
		Name = "Row" .. tabObj.RowCount,
		Size = UDim2.new(1, -6, 0, height or 40),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		LayoutOrder = tabObj.RowCount,
		ZIndex = 5,
	}, tabObj.Page)
	corner(row, 9)

	local s = stroke(row, COLOR.Stroke, 1, 1)

	if interactive ~= false then
		hookHover(row, s)
	end

	return row, s
end

local function addTitle(row, text, width, y)
	return new("TextLabel", {
		Position = UDim2.fromOffset(14, y or 0),
		Size = width and UDim2.new(0, width, 1, 0) or UDim2.new(1, -100, 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		Text = tostring(text or ""),
		TextSize = 13,
		TextColor3 = COLOR.Text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 6,
	}, row)
end

local function addChevron(row)
	return new("TextLabel", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(12, 12),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		Text = "›",
		TextSize = 16,
		TextColor3 = COLOR.TextDim,
		ZIndex = 6,
	}, row)
end

-- 注意：tabObj.Button / tabObj.Label 会被 CreateTabEx 的兼容接口覆盖成函数，
-- 所以选中态动画统一走 TabButton / TabLabel 这两个不会被覆盖的字段。
local function tabGuiBtn(t)
	return t.TabButton or t.Button
end

local function tabGuiLabel(t)
	return t.TabLabel or t.Label
end

local function selectTab(tabObj)
	if activeTab == tabObj then
		return
	end
	closeMenu()

	local prev = activeTab
	activeTab = tabObj

	if prev then
		prev.Active = false
		prev.Page.Visible = false
		tween(tabGuiBtn(prev), 0.16, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
		tween(tabGuiLabel(prev), 0.14, { TextColor3 = COLOR.TextDim }, Enum.EasingStyle.Quad)
		tween(prev.Indicator, 0.16, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
	end

	tabObj.Active = true
	tabObj.Page.Visible = true
	tween(tabGuiBtn(tabObj), 0.18, { BackgroundTransparency = 0.92 }, Enum.EasingStyle.Quad)
	tween(tabGuiLabel(tabObj), 0.16, { TextColor3 = COLOR.Text }, Enum.EasingStyle.Quad)
	tween(tabObj.Indicator, 0.18, { BackgroundTransparency = 0 }, Enum.EasingStyle.Quad)
end

-- ======================== 控件：按钮 ========================
local function CreateButton(tabObj, title, callback, desc)
	local row, rowStroke = addRow(tabObj, desc and 52 or 42, false)

	local label = addTitle(row, title, nil, desc and 8 or 0)
	if desc then
		label.Size = UDim2.new(1, -40, 0, 17)
		label.TextYAlignment = Enum.TextYAlignment.Center
		new("TextLabel", {
			Position = UDim2.fromOffset(14, 27),
			Size = UDim2.new(1, -40, 0, 14),
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			Text = tostring(desc),
			TextSize = 10,
			TextColor3 = COLOR.TextDim,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 6,
		}, row)
	else
		label.Y.Scale = 0
		label.Position = UDim2.fromOffset(14, 0)
		label.Size = UDim2.new(1, -40, 1, 0)
	end

	local arrow = addChevron(row)
	arrow.Text = "›"

	local hit = new("TextButton", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 8,
	}, row)
	corner(hit, 9)

	hit.MouseEnter:Connect(function()
		tween(row, 0.12, { BackgroundTransparency = 0.9 }, Enum.EasingStyle.Quad)
		tween(rowStroke, 0.12, { Transparency = 0.85 }, Enum.EasingStyle.Quad)
		tween(arrow, 0.12, { TextColor3 = COLOR.Accent }, Enum.EasingStyle.Quad)
	end)
	hit.MouseLeave:Connect(function()
		tween(row, 0.12, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
		tween(rowStroke, 0.12, { Transparency = 1 }, Enum.EasingStyle.Quad)
		tween(arrow, 0.12, { TextColor3 = COLOR.TextDim }, Enum.EasingStyle.Quad)
	end)
	hit.MouseButton1Down:Connect(function()
		tween(row, 0.08, { BackgroundTransparency = 0.78 }, Enum.EasingStyle.Quad)
	end)
	hit.MouseButton1Up:Connect(function()
		tween(row, 0.16, { BackgroundTransparency = 0.9 }, Enum.EasingStyle.Quad)
	end)

	hit.MouseButton1Click:Connect(function()
		if type(callback) == "function" then
			local ok, err = pcall(callback)
			if not ok then
				warn("[OrigamiUI] 按钮回调出错: " .. tostring(err))
			end
		end
	end)

	return { Row = row, Button = hit, Label = label }
end

-- ======================== 控件：开关 ========================
local function CreateToggle(tabObj, title, defaultValue, callback, desc)
	local row = addRow(tabObj, desc and 52 or 42, false)
	addTitle(row, title, nil, desc and 6 or 0)

	if desc then
		new("TextLabel", {
			Position = UDim2.fromOffset(14, 27),
			Size = UDim2.new(1, -90, 0, 14),
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			Text = tostring(desc),
			TextSize = 10,
			TextColor3 = COLOR.TextDim,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 6,
		}, row)
	end

	local track = new("Frame", {
		Name = "Track",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(44, 22),
		BackgroundColor3 = COLOR.Sunken,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		ZIndex = 6,
	}, row)
	corner(track, 11)
	local trackStroke = stroke(track, COLOR.Stroke, 0.85, 1)

	local knob = new("Frame", {
		Name = "Knob",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromOffset(3, 11),
		Size = UDim2.fromOffset(16, 16),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
		ZIndex = 7,
	}, track)
	corner(knob, 8)

	local hit = new("TextButton", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 8,
	}, row)
	corner(hit, 9)

	local value = defaultValue and true or false

	local function paint(instant)
		local tw = instant and 0.12 or 0.16
		if value then
			tween(track, tw, { BackgroundColor3 = COLOR.Accent, BackgroundTransparency = 0.15 }, Enum.EasingStyle.Quad)
			tween(knob, tw, { Position = UDim2.fromOffset(25, 11) }, Enum.EasingStyle.Quad)
			tween(trackStroke, tw, { Transparency = 0.45 }, Enum.EasingStyle.Quad)
		else
			tween(track, tw, { BackgroundColor3 = COLOR.Sunken, BackgroundTransparency = 0.1 }, Enum.EasingStyle.Quad)
			tween(knob, tw, { Position = UDim2.fromOffset(3, 11) }, Enum.EasingStyle.Quad)
			tween(trackStroke, tw, { Transparency = 0.85 }, Enum.EasingStyle.Quad)
		end
	end

	hit.MouseButton1Click:Connect(function()
		value = not value
		paint(false)
		if type(callback) == "function" then
			local ok, err = pcall(callback, value)
			if not ok then
				warn("[OrigamiUI] 开关回调出错: " .. tostring(err))
			end
		end
	end)

	-- 初次不做动画，直接到位
	if value then
		track.BackgroundColor3 = COLOR.Accent
		track.BackgroundTransparency = 0.15
		knob.Position = UDim2.fromOffset(25, 11)
		trackStroke.Transparency = 0.45
	end

	return {
		Row = row,
		Get = function()
			return value
		end,
		Set = function(v)
			value = v and true or false
			paint(true)
		end,
	}
end

-- ======================== 控件：滑块 ========================
local function CreateSlider(tabObj, title, minValue, maxValue, defaultValue, callback, suffix, stepValue)
	local lo = tonumber(minValue) or 0
	local hi = tonumber(maxValue) or 100
	if hi <= lo then
		hi = lo + 1
	end
	local step = tonumber(stepValue)
	if step and step <= 0 then
		step = nil
	end

	local row = addRow(tabObj, 52, false)
	addTitle(row, title, nil, 6)

	local valueLabel = new("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 6),
		Size = UDim2.fromOffset(120, 16),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		Text = "",
		TextSize = 11,
		TextColor3 = COLOR.Accent2,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 6,
	}, row)

	local track = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 14, 0, 38),
		Size = UDim2.new(1, -28, 0, 4),
		BackgroundColor3 = COLOR.Sunken,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		ZIndex = 6,
	}, row)
	corner(track, 2)

	local fill = new("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = COLOR.Accent,
		BorderSizePixel = 0,
		ZIndex = 7,
	}, track)
	corner(fill, 2)
	new("UIGradient", { Color = accentSequence(), Rotation = 0 }, fill)

	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(13, 13),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
		ZIndex = 8,
	}, track)
	corner(knob, 7)
	new("UIStroke", { Color = COLOR.Accent, Transparency = 0.15, Thickness = 1.5 }, knob)

	local hit = new("TextButton", {
		Position = UDim2.fromOffset(0, 26),
		Size = UDim2.new(1, 0, 0, 26),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 9,
	}, row)

	local value = math.clamp(tonumber(defaultValue) or lo, lo, hi)
	local ownerInput = nil

	local function formatValue()
		local shown = math.round(value * 100) / 100
		local body = (shown % 1 == 0) and tostring(math.floor(shown)) or tostring(shown)
		return body .. (suffix and tostring(suffix) or "")
	end

	local function paint(fire)
		local ratio = (value - lo) / (hi - lo)
		fill.Size = UDim2.fromScale(ratio, 1)
		knob.Position = UDim2.fromScale(ratio, 0.5)
		valueLabel.Text = formatValue()
		if fire and type(callback) == "function" then
			local ok, err = pcall(callback, value)
			if not ok then
				warn("[OrigamiUI] 滑块回调出错: " .. tostring(err))
			end
		end
	end

	local function setFromX(x)
		local ap, as = track.AbsolutePosition, track.AbsoluteSize
		local ratio = math.clamp((x - ap.X) / math.max(as.X, 1), 0, 1)
		local v = lo + (hi - lo) * ratio
		if step then
			v = lo + math.floor((v - lo) / step + 0.5) * step
			v = math.clamp(v, lo, hi)
		end
		value = v
		paint(true)
	end

	hit.InputBegan:Connect(function(input)
		if ownerInput then
			return
		end
		local t = input.UserInputType
		if t ~= Enum.UserInputType.MouseButton1 and t ~= Enum.UserInputType.Touch then
			return
		end
		ownerInput = input
		setFromX(input.Position.X)
	end)

	UserInputService.InputChanged:Connect(function(input)
		if not ownerInput or input ~= ownerInput then
			return
		end
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseMovement or t == Enum.UserInputType.Touch then
			setFromX(input.Position.X)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input == ownerInput then
			ownerInput = nil
		end
	end)

	paint(false)

	return {
		Row = row,
		Get = function()
			return value
		end,
		Set = function(v, fire)
			value = math.clamp(tonumber(v) or lo, lo, hi)
			if step then
				value = lo + math.floor((value - lo) / step + 0.5) * step
			end
			paint(fire == true)
		end,
	}
end

-- ======================== 下拉菜单：定位与开关 ========================
local function positionMenu(menu, row, contentHeight)
	local s = panelScale.Scale
	if s <= 0 then
		s = 1
	end

	local rowAbs, rowSize = row.AbsolutePosition, row.AbsoluteSize
	local panelAbs = panel.AbsolutePosition
	local panelH = panel.AbsoluteSize.Y / s

	local x = (rowAbs.X - panelAbs.X) / s
	local yTop = (rowAbs.Y - panelAbs.Y) / s
	local w = rowSize.X / s
	local rowH = rowSize.Y / s
	local h = math.min(contentHeight, 168)

	local below = panelH - (yTop + rowH) - 8
	local above = yTop - 8
	local y
	if below >= h then
		y = yTop + rowH + 4
	elseif above >= h then
		y = yTop - h - 4
	else
		y = math.clamp(yTop + rowH + 4, 4, math.max(4, panelH - h - 4))
	end
	y = math.clamp(y, 4, math.max(4, panelH - h - 4))

	menu.Position = UDim2.fromOffset(x, y)
	menu.Size = UDim2.fromOffset(w, h)
end

local function makeMenu()
	local menu = new("CanvasGroup", {
		Name = "Menu",
		BackgroundColor3 = Color3.fromRGB(24, 26, 33),
		BackgroundTransparency = 0.02,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		GroupTransparency = 1,
		Visible = false,
		ZIndex = 40,
		Parent = panel,
	})
	corner(menu, 10)
	stroke(menu, COLOR.Accent, 0.55, 1)

	local list = new("ScrollingFrame", {
		Name = "List",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = COLOR.Accent,
		ScrollBarImageTransparency = 0.3,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ElasticBehavior = Enum.ElasticBehavior.Never,
		ZIndex = 41,
	}, menu)

	new("UIListLayout", {
		Padding = UDim.new(0, 2),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, list)

	new("UIPadding", {
		PaddingLeft = UDim.new(0, 4),
		PaddingRight = UDim.new(0, 4),
		PaddingTop = UDim.new(0, 4),
		PaddingBottom = UDim.new(0, 4),
	}, list)

	return menu, list
end

-- ======================== 控件：单/多选下拉 ========================
local function CreateDropdown(tabObj, title, options, defaultOption, callback, multi)
	options = options or {}

	local row = addRow(tabObj, 42, false)
	addTitle(row, title, nil)
	addChevron(row)

	local valueLabel = new("TextLabel", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -26, 0.5, 0),
		Size = UDim2.fromOffset(130, 42),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = "",
		TextSize = 12,
		TextColor3 = COLOR.Accent2,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 6,
	}, row)

	local hit = new("TextButton", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 8,
	}, row)
	corner(hit, 9)

	local menu, list = makeMenu()

	local chosen = {}
	if multi then
		if type(defaultOption) == "table" then
			for _, v in ipairs(defaultOption) do
				chosen[tostring(v)] = true
			end
		elseif defaultOption ~= nil then
			chosen[tostring(defaultOption)] = true
		end
	else
		if defaultOption == nil and #options > 0 then
			defaultOption = options[1]
		end
		chosen[tostring(defaultOption)] = true
	end

	local items = {}

	local function chosenList()
		local out = {}
		for _, opt in ipairs(options) do
			if chosen[tostring(opt)] then
				table.insert(out, opt)
			end
		end
		return out
	end

	local function paintValue()
		local picked = chosenList()
		if #picked == 0 then
			valueLabel.Text = "未选择"
		elseif multi and #picked > 2 then
			valueLabel.Text = tostring(#picked) .. " 项"
		else
			local parts = {}
			for _, v in ipairs(picked) do
				table.insert(parts, tostring(v))
			end
			valueLabel.Text = table.concat(parts, " / ")
		end
	end

	local function paintItems()
		for _, item in ipairs(items) do
			local on = chosen[tostring(item.Value)] == true
			item.Label.TextColor3 = on and COLOR.Accent2 or COLOR.Text
			item.Dot.BackgroundTransparency = on and 0 or 1
		end
	end

	for i, opt in ipairs(options) do
		local item = new("TextButton", {
			Size = UDim2.new(1, 0, 0, 28),
			BackgroundColor3 = Color3.fromRGB(255, 255, 255),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			LayoutOrder = i,
			ZIndex = 42,
			Parent = list,
		})
		corner(item, 7)

		local dot = new("Frame", {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromOffset(9, 14),
			Size = UDim2.fromOffset(5, 5),
			BackgroundColor3 = COLOR.Accent2,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 43,
		}, item)
		corner(dot, 99)

		local label = new("TextLabel", {
			Position = UDim2.fromOffset(20, 0),
			Size = UDim2.new(1, -26, 1, 0),
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			Text = tostring(opt),
			TextSize = 12,
			TextColor3 = COLOR.Text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 43,
		}, item)

		table.insert(items, { Value = opt, Label = label, Dot = dot })

		item.MouseEnter:Connect(function()
			tween(item, 0.1, { BackgroundTransparency = 0.9 }, Enum.EasingStyle.Quad)
		end)
		item.MouseLeave:Connect(function()
			tween(item, 0.1, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
		end)

		item.MouseButton1Click:Connect(function()
			if multi then
				local key = tostring(opt)
				chosen[key] = (not chosen[key]) or nil
			else
				chosen = { [tostring(opt)] = true }
			end
			paintItems()
			paintValue()
			if type(callback) == "function" then
				local ok, err
				if multi then
					ok, err = pcall(callback, chosenList(), opt)
				else
					ok, err = pcall(callback, opt)
				end
				if not ok then
					warn("[OrigamiUI] 下拉回调出错: " .. tostring(err))
				end
			end
			if not multi then
				closeMenu()
			end
		end)
	end

	paintItems()
	paintValue()

	local contentHeight = #options * 30 + 8

	hit.MouseButton1Click:Connect(function()
		if activeMenu == menu then
			closeMenu()
			return
		end
		closeMenu()
		activeMenu = menu
		positionMenu(menu, row, contentHeight)
		menu.Visible = true
		menu.GroupTransparency = 1
		tween(menu, 0.16, { GroupTransparency = 0 }, Enum.EasingStyle.Quint)
	end)

	return {
		Row = row,
		Get = function()
			if multi then
				return chosenList()
			end
			return chosenList()[1]
		end,
		Set = function(v)
			if multi and type(v) == "table" then
				chosen = {}
				for _, item in ipairs(v) do
					chosen[tostring(item)] = true
				end
			else
				chosen = { [tostring(v)] = true }
			end
			paintItems()
			paintValue()
		end,
		Close = closeMenu,
	}
end

local function CreateMultiDropdown(tabObj, title, options, defaults, callback)
	return CreateDropdown(tabObj, title, options, defaults, callback, true)
end

-- ======================== 控件：输入框 ========================
local function CreateInput(tabObj, title, defaultText, callback, multiline, height)
	local rowHeight = height or (multiline and 92 or 42)
	local row = addRow(tabObj, rowHeight, false)

	new("TextLabel", {
		Position = UDim2.fromOffset(14, 6),
		Size = UDim2.new(1, -28, 0, 16),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		Text = tostring(title or ""),
		TextSize = 12,
		TextColor3 = COLOR.Text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 6,
	}, row)

	local box = new("TextBox", {
		Position = UDim2.fromOffset(10, multiline and 26 or 22),
		Size = UDim2.new(1, -20, 1, multiline and -34 or -26),
		BackgroundColor3 = COLOR.Sunken,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		Font = Enum.Font.Gotham,
		Text = tostring(defaultText or ""),
		PlaceholderText = "输入…",
		PlaceholderColor3 = COLOR.TextDim,
		TextSize = 12,
		TextColor3 = COLOR.Text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextWrapped = multiline and true or false,
		MultiLine = multiline and true or false,
		ClearTextOnFocus = false,
		ZIndex = 6,
	}, row)
	corner(box, 7)

	local boxStroke = stroke(box, COLOR.Accent, 0.9, 1)

	box.Focused:Connect(function()
		tween(boxStroke, 0.14, { Transparency = 0.15 }, Enum.EasingStyle.Quad)
	end)
	box.FocusLost:Connect(function(enterPressed)
		tween(boxStroke, 0.14, { Transparency = 0.9 }, Enum.EasingStyle.Quad)
		if type(callback) == "function" then
			local ok, err = pcall(callback, box.Text, enterPressed)
			if not ok then
				warn("[OrigamiUI] 输入框回调出错: " .. tostring(err))
			end
		end
	end)

	return {
		Row = row,
		TextBox = box,
		Get = function()
			return box.Text
		end,
		Set = function(v)
			box.Text = tostring(v or "")
		end,
	}
end

local function CreateTextArea(tabObj, title, defaultText, callback)
	return CreateInput(tabObj, title, defaultText, callback, true, 96)
end

-- ======================== 控件：按键绑定 ========================
local function keyName(keyCode)
	if keyCode == nil then
		return "--"
	end
	local ok, s = pcall(tostring, keyCode)
	if not ok then
		return "--"
	end
	return (s:gsub("Enum.KeyCode.", ""))
end

local function CreateKeybind(tabObj, title, defaultKey, callback)
	local row = addRow(tabObj, 42, false)
	addTitle(row, title, nil)

	local box = new("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(96, 26),
		BackgroundColor3 = COLOR.Sunken,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = Enum.Font.GothamMedium,
		Text = "",
		TextSize = 11,
		TextColor3 = COLOR.Text,
		ZIndex = 6,
	}, row)
	corner(box, 7)
	local boxStroke = stroke(box, COLOR.Accent, 0.85, 1)

	local key = defaultKey
	local waiting = false

	local function paint()
		if waiting then
			box.Text = "按任意键…"
			box.TextColor3 = COLOR.Accent2
			boxStroke.Transparency = 0.3
		elseif key then
			box.Text = keyName(key)
			box.TextColor3 = COLOR.Text
			boxStroke.Transparency = 0.85
		else
			box.Text = "未绑定"
			box.TextColor3 = COLOR.TextDim
			boxStroke.Transparency = 0.85
		end
	end
	paint()

	box.MouseButton1Click:Connect(function()
		waiting = not waiting
		paint()
	end)

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		if waiting then
			if input.KeyCode ~= Enum.KeyCode.Unknown then
				key = input.KeyCode
				waiting = false
				paint()
				if type(callback) == "function" then
					pcall(callback, key, keyName(key))
				end
			end
			return
		end
		if key and input.KeyCode == key then
			if type(callback) == "function" then
				pcall(callback, key, keyName(key), true)
			end
		end
	end)

	return {
		Row = row,
		Get = function()
			return key, keyName(key)
		end,
		Set = function(v)
			key = v
			waiting = false
			paint()
		end,
	}
end

-- ======================== 控件：颜色选择 ========================
local function CreateColorPicker(tabObj, title, defaultColor, callback)
	local color = defaultColor
	if typeof(color) ~= "Color3" then
		color = COLOR.Accent
	end

	local row = addRow(tabObj, 42, false)
	addTitle(row, title, nil)

	local swatch = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(54, 22),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		ZIndex = 6,
	}, row)
	corner(swatch, 6)
	stroke(swatch, Color3.fromRGB(255, 255, 255), 0.7, 1)

	local hexLabel = new("TextLabel", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -72, 0.5, 0),
		Size = UDim2.fromOffset(86, 22),
		BackgroundTransparency = 1,
		Font = Enum.Font.Code,
		Text = "",
		TextSize = 11,
		TextColor3 = COLOR.TextDim,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 6,
	}, row)

	local hit = new("TextButton", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 8,
	}, row)
	corner(hit, 9)

	local function paint(fire)
		swatch.BackgroundColor3 = color
		hexLabel.Text = string.format(
			"#%02X%02X%02X",
			math.round(color.R * 255),
			math.round(color.G * 255),
			math.round(color.B * 255)
		)
		if fire and type(callback) == "function" then
			local ok, err = pcall(callback, color)
			if not ok then
				warn("[OrigamiUI] 颜色回调出错: " .. tostring(err))
			end
		end
	end

	paint(false)

	local rSlider = CreateSlider(tabObj, "R 红", 0, 255, math.round(color.R * 255), function(v)
		color = Color3.fromRGB(math.round(v), math.round(color.G * 255), math.round(color.B * 255))
		paint(true)
	end)
	local gSlider = CreateSlider(tabObj, "G 绿", 0, 255, math.round(color.G * 255), function(v)
		color = Color3.fromRGB(math.round(color.R * 255), math.round(v), math.round(color.B * 255))
		paint(true)
	end)
	local bSlider = CreateSlider(tabObj, "B 蓝", 0, 255, math.round(color.B * 255), function(v)
		color = Color3.fromRGB(math.round(color.R * 255), math.round(color.G * 255), math.round(v))
		paint(true)
	end)

	local subRows = { rSlider.Row, gSlider.Row, bSlider.Row }
	local expanded = false

	local function setExpanded(v)
		expanded = v and true or false
		for _, r in ipairs(subRows) do
			r.Visible = expanded
		end
	end
	setExpanded(false)

	hit.MouseButton1Click:Connect(function()
		setExpanded(not expanded)
	end)

	return {
		Row = row,
		Get = function()
			return color
		end,
		Set = function(c)
			if typeof(c) ~= "Color3" then
				return
			end
			color = c
			rSlider.Set(math.round(c.R * 255), false)
			gSlider.Set(math.round(c.G * 255), false)
			bSlider.Set(math.round(c.B * 255), false)
			paint(false)
		end,
	}
end

-- ======================== 控件：分段 / 进度 / 图片 / 文本 / 分隔 ========================
local function CreateSegment(tabObj, title, options, defaultOption, callback)
	options = options or {}
	local row = addRow(tabObj, 42, false)
	addTitle(row, title, nil)

	local n = math.max(#options, 1)
	local host = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(math.max(72, 28 * n + 6), 24),
		BackgroundColor3 = COLOR.Sunken,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		ZIndex = 6,
	}, row)
	corner(host, 12)

	local inner = new("Frame", {
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -4, 1, -4),
		BackgroundTransparency = 1,
		ZIndex = 7,
	}, host)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 2),
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	}, inner)

	local buttons = {}
	local current = 1
	for i, opt in ipairs(options) do
		if tostring(opt) == tostring(defaultOption) then
			current = i
			break
		end
	end

	local function paint()
		for i, b in ipairs(buttons) do
			local on = (i == current)
			b.Button.BackgroundTransparency = on and 0 or 1
			b.Label.TextColor3 = on and Color3.fromRGB(14, 15, 20) or COLOR.TextDim
		end
	end

	for i, opt in ipairs(options) do
		local b = new("TextButton", {
			Size = UDim2.new(1 / n, -2, 1, 0),
			BackgroundColor3 = COLOR.Accent,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			LayoutOrder = i,
			ZIndex = 8,
		}, inner)
		corner(b, 10)

		local lbl = new("TextLabel", {
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamMedium,
			Text = tostring(opt),
			TextSize = 11,
			TextColor3 = COLOR.TextDim,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 9,
		}, b)

		table.insert(buttons, { Button = b, Label = lbl })

		b.MouseButton1Click:Connect(function()
			if current == i then
				return
			end
			current = i
			paint()
			if type(callback) == "function" then
				pcall(callback, opt, i)
			end
		end)
	end

	paint()

	return {
		Row = row,
		Get = function()
			return options[current], current
		end,
		Set = function(v)
			for i, opt in ipairs(options) do
				if tostring(opt) == tostring(v) or i == tonumber(v) then
					current = i
					paint()
					return
				end
			end
		end,
	}
end

local function CreateProgress(tabObj, title, value, text)
	local row = addRow(tabObj, 46, false)
	addTitle(row, title, nil, 6)

	local pct = new("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 6),
		Size = UDim2.fromOffset(96, 16),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		Text = "0%",
		TextSize = 11,
		TextColor3 = COLOR.Accent2,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 6,
	}, row)

	local track = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 14, 0, 34),
		Size = UDim2.new(1, -28, 0, 6),
		BackgroundColor3 = COLOR.Sunken,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		ZIndex = 6,
	}, row)
	corner(track, 3)

	local fill = new("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = COLOR.Accent,
		BorderSizePixel = 0,
		ZIndex = 7,
	}, track)
	corner(fill, 3)
	new("UIGradient", { Color = accentSequence(), Rotation = 0 }, fill)

	local function paint(v, label)
		local ratio = math.clamp((tonumber(v) or 0) / 100, 0, 1)
		tween(fill, 0.18, { Size = UDim2.fromScale(ratio, 1) }, Enum.EasingStyle.Quad)
		pct.Text = label or (tostring(math.floor(ratio * 100 + 0.5)) .. "%")
	end

	paint(value, text)

	return {
		Row = row,
		Set = function(v, label)
			paint(v, label)
		end,
	}
end

local function CreateImage(tabObj, image, height, caption)
	local h = tonumber(height) or 104
	local row = addRow(tabObj, h, false)

	local img = new("ImageLabel", {
		Position = UDim2.fromOffset(6, 6),
		Size = UDim2.new(1, -12, 1, -12),
		BackgroundColor3 = COLOR.Sunken,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		Image = tostring(image or ""),
		ScaleType = Enum.ScaleType.Crop,
		ZIndex = 6,
	}, row)
	corner(img, 9)

	if caption and tostring(caption) ~= "" then
		local cap = new("TextLabel", {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 12, 1, -8),
			Size = UDim2.new(1, -24, 0, 14),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamMedium,
			Text = tostring(caption),
			TextSize = 10,
			TextColor3 = Color3.fromRGB(255, 255, 255),
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 7,
		}, row)
		cap.TextStrokeTransparency = 0.4
	end

	return {
		Row = row,
		Image = img,
		Set = function(u)
			img.Image = tostring(u or "")
		end,
	}
end

local function CreateLabel(tabObj, text, desc)
	tabObj.RowCount = tabObj.RowCount + 1
	local row = new("Frame", {
		Name = "Label" .. tabObj.RowCount,
		Size = UDim2.new(1, -6, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		LayoutOrder = tabObj.RowCount,
		ZIndex = 5,
	}, tabObj.Page)

	new("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, row)
	new("UIPadding", {
		PaddingTop = UDim.new(0, 3),
		PaddingBottom = UDim.new(0, 3),
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 8),
	}, row)

	local main = new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = tostring(text or ""),
		TextSize = 11,
		TextColor3 = COLOR.TextDim,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		LayoutOrder = 1,
		ZIndex = 6,
	}, row)

	local sub = nil
	if desc and tostring(desc) ~= "" then
		sub = new("TextLabel", {
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			Text = tostring(desc),
			TextSize = 10,
			TextColor3 = COLOR.TextDim,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			LayoutOrder = 2,
			ZIndex = 6,
		}, row)
	end

	return {
		Row = row,
		Set = function(t)
			main.Text = tostring(t or "")
		end,
		SetDesc = function(t)
			if sub then
				sub.Text = tostring(t or "")
			end
		end,
	}
end

local function CreateParagraph(tabObj, title, content)
	tabObj.RowCount = tabObj.RowCount + 1
	local row = new("Frame", {
		Name = "Para" .. tabObj.RowCount,
		Size = UDim2.new(1, -6, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 0.96,
		BorderSizePixel = 0,
		LayoutOrder = tabObj.RowCount,
		ZIndex = 5,
	}, tabObj.Page)
	corner(row, 9)
	stroke(row, COLOR.Stroke, 0.95, 1)

	new("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, row)
	new("UIPadding", {
		PaddingTop = UDim.new(0, 10),
		PaddingBottom = UDim.new(0, 10),
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 12),
	}, row)

	local head = new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		Text = tostring(title or ""),
		TextSize = 12,
		TextColor3 = COLOR.Text,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 1,
		ZIndex = 6,
	}, row)

	local body = new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = tostring(content or ""),
		TextSize = 11,
		TextColor3 = COLOR.TextDim,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		LayoutOrder = 2,
		ZIndex = 6,
	}, row)

	return {
		Row = row,
		SetTitle = function(t)
			head.Text = tostring(t or "")
		end,
		SetDesc = function(t)
			body.Text = tostring(t or "")
		end,
	}
end

local function CreateSection(tabObj, text)
	tabObj.RowCount = tabObj.RowCount + 1
	local row = new("Frame", {
		Name = "Section" .. tabObj.RowCount,
		Size = UDim2.new(1, -6, 0, 26),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		LayoutOrder = tabObj.RowCount,
		ZIndex = 5,
	}, tabObj.Page)

	local lbl = new("TextLabel", {
		Position = UDim2.fromOffset(8, 0),
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		Text = tostring(text or ""),
		TextSize = 10,
		TextColor3 = COLOR.TextDim,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 6,
	}, row)

	new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromOffset(0, 13),
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = COLOR.Stroke,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 5,
	}, row)

	return { Row = row, SetText = function(t)
		lbl.Text = tostring(t or "")
	end }
end

local function CreateSpacer(tabObj, height)
	tabObj.RowCount = tabObj.RowCount + 1
	local row = new("Frame", {
		Name = "Spacer" .. tabObj.RowCount,
		Size = UDim2.new(1, -6, 0, tonumber(height) or 8),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		LayoutOrder = tabObj.RowCount,
		ZIndex = 5,
	}, tabObj.Page)
	return { Row = row }
end

-- ======================== 页签 ========================
local function CreateTab(title)
	local index = #tabs + 1

	local button = new("TextButton", {
		Name = "Tab" .. index,
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		LayoutOrder = index,
		ZIndex = 5,
	}, tabHost)
	corner(button, 9)

	local indicator = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromOffset(0, 17),
		Size = UDim2.fromOffset(3, 14),
		BackgroundColor3 = COLOR.Accent,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 7,
	}, button)
	corner(indicator, 2)

	local label = new("TextLabel", {
		Position = UDim2.fromOffset(13, 0),
		Size = UDim2.new(1, -20, 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		Text = tostring(title or ("标签" .. index)),
		TextSize = 12,
		TextColor3 = COLOR.TextDim,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 6,
	}, button)

	local page = new("ScrollingFrame", {
		Name = "Page" .. index,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = COLOR.Accent,
		ScrollBarImageTransparency = 0.4,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ElasticBehavior = Enum.ElasticBehavior.Never,
		Visible = false,
		ZIndex = 5,
	}, contentHost)

	new("UIListLayout", {
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, page)

	new("UIPadding", {
		PaddingRight = UDim.new(0, 6),
		PaddingBottom = UDim.new(0, 8),
	}, page)

	local tabObj = {
		Index = index,
		Name = tostring(title or ""),
		Page = page,
		Button = button,
		Label = label,
		TabButton = button,
		TabLabel = label,
		Indicator = indicator,
		RowCount = 0,
		Active = false,
	}

	button.MouseButton1Click:Connect(function()
		selectTab(tabObj)
	end)
	button.MouseEnter:Connect(function()
		if not tabObj.Active then
			tween(button, 0.12, { BackgroundTransparency = 0.95 }, Enum.EasingStyle.Quad)
		end
	end)
	button.MouseLeave:Connect(function()
		if not tabObj.Active then
			tween(button, 0.12, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
		end
	end)

	table.insert(tabs, tabObj)

	if #tabs == 1 then
		tabObj.Active = true
		button.BackgroundTransparency = 0.92
		label.TextColor3 = COLOR.Text
		indicator.BackgroundTransparency = 0
		page.Visible = true
		activeTab = tabObj
	end

	return tabObj
end

-- ======================== 通知 ========================
local notifyHost = new("Frame", {
	Name = "NotifyHost",
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -12, 0, 14),
	Size = UDim2.fromOffset(240, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
	BackgroundTransparency = 1,
	ZIndex = 60,
	Parent = gui,
})

new("UIListLayout", {
	Padding = UDim.new(0, 8),
	SortOrder = Enum.SortOrder.LayoutOrder,
	HorizontalAlignment = Enum.HorizontalAlignment.Right,
}, notifyHost)

local notifySerial = 0

local function Notify(opts)
	if type(opts) == "string" then
		opts = { Content = opts }
	end
	opts = opts or {}

	notifySerial = notifySerial + 1

	local card = new("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Color3.fromRGB(22, 24, 31),
		BackgroundTransparency = 0.04,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		LayoutOrder = notifySerial,
		ZIndex = 61,
		Parent = notifyHost,
	})
	corner(card, 11)

	local cardStroke = stroke(card, COLOR.Accent, 0.5, 1)

	local accentBar = new("Frame", {
		Position = UDim2.fromOffset(0, 11),
		Size = UDim2.new(0, 3, 0, 18),
		BackgroundColor3 = COLOR.Accent,
		BorderSizePixel = 0,
		ZIndex = 63,
	}, card)
	corner(accentBar, 2)

	local cardScale = new("UIScale", { Scale = 0.94 }, card)

	new("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, card)
	new("UIPadding", {
		PaddingTop = UDim.new(0, 10),
		PaddingBottom = UDim.new(0, 10),
		PaddingLeft = UDim.new(0, 14),
		PaddingRight = UDim.new(0, 12),
	}, card)

	local head = nil
	if opts.Title ~= false then
		head = new("TextLabel", {
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold,
			Text = tostring(opts.Title or "提示"),
			TextSize = 12,
			TextColor3 = COLOR.Text,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			LayoutOrder = 1,
			ZIndex = 62,
		}, card)
	end

	local body = new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = tostring(opts.Content or ""),
		TextSize = 11,
		TextColor3 = COLOR.TextDim,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 2,
		ZIndex = 62,
	}, card)

	local alpha = Instance.new("NumberValue")
	alpha.Parent = card
	alpha.Value = 0

	local function render()
		local a = alpha.Value
		card.BackgroundTransparency = 1 - (1 - 0.04) * a
		cardStroke.Transparency = 1 - (1 - 0.5) * a
		accentBar.BackgroundTransparency = 1 - a
		body.TextTransparency = 1 - a
		if head then
			head.TextTransparency = 1 - a
		end
	end
	alpha.Changed:Connect(render)
	render()

	tween(alpha, 0.2, { Value = 1 }, Enum.EasingStyle.Quint)
	tween(cardScale, 0.24, { Scale = 1 }, Enum.EasingStyle.Back)

	local dead = false
	local function dismiss()
		if dead then
			return
		end
		dead = true
		tween(alpha, 0.2, { Value = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		local tw = tween(cardScale, 0.2, { Scale = 0.95 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		tw.Completed:Once(function()
			card:Destroy()
		end)
	end

	local tap = new("TextButton", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 64,
	}, card)
	tap.MouseButton1Click:Connect(dismiss)
	task.delay(tonumber(opts.Duration) or 3.2, dismiss)

	return { Dismiss = dismiss }
end

-- ======================== 通用对话框 ========================
local dialogHost = new("Frame", {
	Name = "DialogHost",
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	Visible = false,
	ZIndex = 80,
	Parent = gui,
})

local dialogOverlay = new("TextButton", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Text = "",
	AutoButtonColor = false,
	ZIndex = 80,
}, dialogHost)

local dialogCard = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(304, 172),
	BackgroundColor3 = Color3.fromRGB(20, 22, 28),
	BackgroundTransparency = 0.02,
	BorderSizePixel = 0,
	ClipsDescendants = true,
	ZIndex = 81,
}, dialogHost)
corner(dialogCard, 15)

local dialogScale = new("UIScale", { Scale = 0.9 }, dialogCard)
local dialogStroke = stroke(dialogCard, COLOR.Accent, 0.5, 1.2)

local dialogTitle = new("TextLabel", {
	Position = UDim2.fromOffset(0, 20),
	Size = UDim2.new(1, 0, 0, 20),
	BackgroundTransparency = 1,
	Font = Enum.Font.GothamBold,
	Text = "确认操作？",
	TextSize = 15,
	TextColor3 = COLOR.Text,
	ZIndex = 82,
}, dialogCard)

local dialogDesc = new("TextLabel", {
	Position = UDim2.fromOffset(18, 46),
	Size = UDim2.new(1, -36, 0, 46),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	Text = "",
	TextSize = 11,
	TextColor3 = COLOR.TextDim,
	TextWrapped = true,
	TextYAlignment = Enum.TextYAlignment.Top,
	ZIndex = 82,
}, dialogCard)

local function makeDialogButton(text, baseColor, isRight)
	local btn = new("TextButton", {
		AnchorPoint = Vector2.new(isRight and 1 or 0, 1),
		Position = UDim2.new(isRight and 1 or 0, isRight and -16 or 16, 1, -16),
		Size = UDim2.fromOffset(128, 34),
		BackgroundColor3 = baseColor,
		BackgroundTransparency = 0.8,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = Enum.Font.GothamMedium,
		Text = text,
		TextSize = 13,
		TextColor3 = COLOR.Text,
		ZIndex = 83,
	}, dialogCard)
	corner(btn, 9)
	local s = stroke(btn, baseColor, 0.4, 1)
	local sc = new("UIScale", { Scale = 1 }, btn)

	btn.MouseEnter:Connect(function()
		tween(btn, 0.14, { BackgroundTransparency = 0.6 }, Enum.EasingStyle.Quad)
		tween(s, 0.14, { Transparency = 0.05 }, Enum.EasingStyle.Quad)
		tween(sc, 0.14, { Scale = 1.04 }, Enum.EasingStyle.Quint)
	end)
	btn.MouseLeave:Connect(function()
		tween(btn, 0.14, { BackgroundTransparency = 0.8 }, Enum.EasingStyle.Quad)
		tween(s, 0.14, { Transparency = 0.4 }, Enum.EasingStyle.Quad)
		tween(sc, 0.14, { Scale = 1 }, Enum.EasingStyle.Quint)
	end)

	return btn
end

local dialogCancel = makeDialogButton("取消", Color3.fromRGB(120, 124, 140), false)
local dialogOk = makeDialogButton("确定", COLOR.Accent, true)

local dialogAlpha = Instance.new("NumberValue")
dialogAlpha.Value = 0

local function dialogRender()
	local a = dialogAlpha.Value
	dialogCard.BackgroundTransparency = 1 - (1 - 0.02) * a
	dialogStroke.Transparency = 1 - (1 - 0.5) * a
	dialogTitle.TextTransparency = 1 - a
	dialogDesc.TextTransparency = 1 - a
	dialogOk.TextTransparency = 1 - a
	dialogCancel.TextTransparency = 1 - a
	dialogOk.BackgroundTransparency = 1 - (1 - 0.8) * a
	dialogCancel.BackgroundTransparency = 1 - (1 - 0.8) * a
end
dialogAlpha.Changed:Connect(dialogRender)
dialogRender()

local dialogOpenFlag = false
local onConfirmFn = nil
local onCancelFn = nil

local function hideDialog(fn)
	if not dialogOpenFlag then
		return
	end
	dialogOpenFlag = false
	tween(dialogAlpha, 0.17, { Value = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	tween(dialogScale, 0.17, { Scale = 0.93 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	tween(dialogOverlay, 0.17, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	task.delay(0.18, function()
		if dialogOpenFlag then
			return
		end
		dialogHost.Visible = false
		if fn then
			task.spawn(function()
				local ok, err = pcall(fn)
				if not ok then
					warn("[OrigamiUI] 对话框回调出错: " .. tostring(err))
				end
			end)
		end
	end)
end

local function Dialog(opts)
	opts = opts or {}
	dialogTitle.Text = tostring(opts.Title or "确认操作？")
	dialogDesc.Text = tostring(opts.Content or opts.Desc or "")
	dialogOk.Text = tostring(opts.ConfirmText or "确定")
	dialogCancel.Text = tostring(opts.CancelText or "取消")
	dialogStroke.Color = opts.Danger and COLOR.Danger or COLOR.Accent
	onConfirmFn = opts.OnConfirm
	onCancelFn = opts.OnCancel

	dialogOpenFlag = true
	dialogHost.Visible = true
	dialogAlpha.Value = 0
	dialogScale.Scale = 0.9
	dialogOverlay.BackgroundTransparency = 1
	dialogRender()

	tween(dialogAlpha, 0.2, { Value = 1 }, Enum.EasingStyle.Quint)
	tween(dialogScale, 0.28, { Scale = 1 }, Enum.EasingStyle.Back)
	tween(dialogOverlay, 0.2, { BackgroundTransparency = 0.42 }, Enum.EasingStyle.Quint)
end

dialogOk.MouseButton1Click:Connect(function()
	hideDialog(onConfirmFn)
end)
dialogCancel.MouseButton1Click:Connect(function()
	hideDialog(onCancelFn)
end)
dialogOverlay.MouseButton1Click:Connect(function()
	hideDialog(onCancelFn)
end)

-- ======================== 页签方法封装（三种命名都能用） ========================
local CoreCreateTab = CreateTab

local function CreateTabEx(title)
	local t = CoreCreateTab(title)

	local function asTable(args)
		if type(args) ~= "table" then
			return { Title = tostring(args) }
		end
		return args
	end

	t.Button = function(_, args)
		args = asTable(args)
		return CreateButton(t, args.Title or args.Name, args.Callback, args.Desc)
	end
	t.CreateButton = t.Button

	t.Toggle = function(_, args)
		args = asTable(args)
		local v = args.Default
		if v == nil then
			v = args.CurrentValue
		end
		return CreateToggle(t, args.Title or args.Name, v, args.Callback, args.Desc)
	end
	t.CreateToggle = t.Toggle

	t.Slider = function(_, args)
		args = asTable(args)
		local range = args.Range or {}
		local lo = args.Min or range[1] or 0
		local hi = args.Max or range[2] or 100
		local def = args.Value
		if def == nil then
			def = args.CurrentValue
		end
		if def == nil then
			def = args.Default
		end
		return CreateSlider(
			t,
			args.Title or args.Name,
			lo,
			hi,
			def or lo,
			args.Callback,
			args.Suffix,
			args.Increment or args.Step
		)
	end
	t.CreateSlider = t.Slider

	t.Dropdown = function(_, args)
		args = asTable(args)
		local options = args.Options or args.Values or {}
		local def = args.CurrentOption
		if def == nil then
			def = args.Value
		end
		if def == nil then
			def = args.Default
		end
		return CreateDropdown(t, args.Title or args.Name, options, def, args.Callback, args.Multi == true or args.MultiSelect == true)
	end
	t.CreateDropdown = t.Dropdown

	t.MultiDropdown = function(_, args)
		args = asTable(args)
		args.Multi = true
		return t.Dropdown(t, args)
	end

	t.Input = function(_, args)
		args = asTable(args)
		local value = args.Value
		if value == nil then
			value = args.CurrentValue
		end
		if value == nil then
			value = args.Default
		end
		return CreateInput(t, args.Title or args.Name, value, args.Callback, args.MultiLine == true, args.Height)
	end
	t.CreateInput = t.Input

	t.TextArea = function(_, args)
		args = asTable(args)
		return CreateTextArea(t, args.Title or args.Name, args.Value or args.Default, args.Callback)
	end

	t.Keybind = function(_, args)
		args = asTable(args)
		return CreateKeybind(t, args.Title or args.Name, args.CurrentKey or args.Key or args.Default, args.Callback)
	end
	t.CreateKeybind = t.Keybind

	t.ColorPicker = function(_, args)
		args = asTable(args)
		return CreateColorPicker(t, args.Title or args.Name, args.Color or args.Default, args.Callback)
	end
	t.CreateColorPicker = t.ColorPicker
	t.Colorpicker = t.ColorPicker

	t.Section = function(_, args)
		local name = args
		if type(args) == "table" then
			name = args.Title or args.Name or args.Text
		end
		return CreateSection(t, name)
	end
	t.CreateSection = t.Section
	t.Divider = t.Section

	t.Label = function(_, args)
		local text = args
		local desc = nil
		if type(args) == "table" then
			text = args.Text or args.Title or args.Name
			desc = args.Desc
		end
		return CreateLabel(t, text, desc)
	end
	t.CreateLabel = t.Label

	t.Paragraph = function(_, args)
		args = asTable(args)
		return CreateParagraph(t, args.Title or args.Name, args.Content or args.Desc)
	end
	t.CreateParagraph = t.Paragraph

	t.Image = function(_, args)
		args = asTable(args)
		return CreateImage(t, args.Image or args.Url or args.Content, args.Height, args.Caption)
	end
	t.CreateImage = t.Image

	t.Progress = function(_, args)
		args = asTable(args)
		return CreateProgress(t, args.Title or args.Name, args.Value or 0, args.Text)
	end
	t.CreateProgress = t.Progress

	t.Segment = function(_, args)
		args = asTable(args)
		return CreateSegment(t, args.Title or args.Name, args.Options or args.Values or {}, args.Default, args.Callback)
	end
	t.CreateSegment = t.Segment

	t.Spacer = function(_, args)
		local h = args
		if type(args) == "table" then
			h = args.Height or args.Size
		end
		return CreateSpacer(t, h)
	end
	t.CreateSpacer = t.Spacer
	t.CreateDivider = t.Section

	return t
end

-- ======================== 兼容层 ========================
local WindUI = {}
function WindUI:CreateWindow(args)
	args = args or {}
	if args.Title then
		titleLabel.Text = tostring(args.Title)
	end
	if args.Subtitle then
		subtitleLabel.Text = tostring(args.Subtitle)
	end
	return {
		Tab = function(_, a)
			a = type(a) == "table" and a or { Title = tostring(a or "标签") }
			return CreateTabEx(a.Title or a.Name or "标签")
		end,
		Notify = function(_, a)
			return Notify(a)
		end,
		Dialog = function(_, a)
			return Dialog(a)
		end,
		SetTitle = function(_, t)
			titleLabel.Text = tostring(t)
		end,
		Destroy = function()
			gui:Destroy()
		end,
	}
end

local Rayfield = {}
function Rayfield:CreateWindow(args)
	args = args or {}
	if args.Name then
		titleLabel.Text = tostring(args.Name)
	end
	local win = {}
	function win:CreateTab(name)
		return CreateTabEx(name)
	end
	win.Tab = win.CreateTab
	function win:Notify(a)
		return Notify(a)
	end
	function win:Dialog(a)
		return Dialog(a)
	end
	function win:Destroy()
		gui:Destroy()
	end
	return win
end

local Orion = {}
function Orion:Window(args)
	args = args or {}
	titleLabel.Text = tostring(args.Title or args.Name or CONFIG.Title)
	local win = {}
	function win:Tab(name)
		if type(name) == "table" then
			name = name.Title or name.Name
		end
		return CreateTabEx(name)
	end
	win.CreateTab = win.Tab
	function win:Notify(a)
		return Notify(a)
	end
	function win:Dialog(a)
		return Dialog(a)
	end
	return win
end

-- ======================== 对外接口 ========================
local OrigamiUI = {}

OrigamiUI.Version = "v6"
OrigamiUI.Gui = gui
OrigamiUI.Panel = panel
OrigamiUI.Mini = miniBtn
OrigamiUI.Config = CONFIG
OrigamiUI.Colors = COLOR
OrigamiUI.Images = IMAGES

OrigamiUI.CreateTab = CreateTabEx
OrigamiUI.SelectTab = selectTab
OrigamiUI.GetTabs = function()
	return tabs
end

OrigamiUI.CreateButton = CreateButton
OrigamiUI.CreateToggle = CreateToggle
OrigamiUI.CreateSlider = CreateSlider
OrigamiUI.CreateDropdown = CreateDropdown
OrigamiUI.CreateMultiDropdown = CreateMultiDropdown
OrigamiUI.CreateInput = CreateInput
OrigamiUI.CreateTextArea = CreateTextArea
OrigamiUI.CreateKeybind = CreateKeybind
OrigamiUI.CreateColorPicker = CreateColorPicker
OrigamiUI.CreateSegment = CreateSegment
OrigamiUI.CreateProgress = CreateProgress
OrigamiUI.CreateImage = CreateImage
OrigamiUI.CreateLabel = CreateLabel
OrigamiUI.CreateParagraph = CreateParagraph
OrigamiUI.CreateSection = CreateSection
OrigamiUI.CreateSpacer = CreateSpacer

OrigamiUI.Notify = Notify
OrigamiUI.Dialog = Dialog

OrigamiUI.Open = openWindow
OrigamiUI.Close = closeWindow
OrigamiUI.Minimize = minimizeWindow
OrigamiUI.Restore = restoreFromMini
OrigamiUI.Toggle = function()
	if state == "open" then
		minimizeWindow()
	elseif state == "mini" then
		restoreFromMini()
	else
		openWindow()
	end
end
OrigamiUI.GetState = function()
	return state
end
OrigamiUI.IsOpen = function()
	return state == "open"
end
OrigamiUI.Destroy = function()
	pcall(function()
		gui:Destroy()
	end)
end

OrigamiUI.SetTitle = function(t)
	CONFIG.Title = tostring(t)
	titleLabel.Text = CONFIG.Title
end
OrigamiUI.SetSubtitle = function(t)
	CONFIG.Subtitle = tostring(t)
	subtitleLabel.Text = CONFIG.Subtitle
end
OrigamiUI.SetFooter = function(t)
	footerText.Text = tostring(t)
end

OrigamiUI.SetAccent = function(color)
	if typeof(color) ~= "Color3" then
		return false
	end
	COLOR.Accent = color
	borderGrad.Color = accentSequence()
	glowStroke.Color = color
	miniStroke.Color = color
	miniGrad.Color = accentSequence()
	for _, tabObj in ipairs(tabs) do
		tabObj.Indicator.BackgroundColor3 = color
	end
	return true
end

OrigamiUI.SetTheme = function(theme)
	if type(theme) ~= "table" then
		return false
	end
	for k, v in pairs(theme) do
		if typeof(v) == "Color3" and COLOR[k] ~= nil then
			COLOR[k] = v
		end
	end
	panel.BackgroundColor3 = COLOR.Panel
	if theme.Accent then
		OrigamiUI.SetAccent(theme.Accent)
	end
	return true
end

OrigamiUI.SetPanelSize = function(w, h)
	local width = math.max(300, tonumber(w) or CONFIG.PanelWidth)
	local height = math.max(220, tonumber(h) or CONFIG.PanelHeight)
	CONFIG.PanelWidth = width
	CONFIG.PanelHeight = height
	panel.Size = UDim2.fromOffset(width, height)
	BASE_SCALE = computeBaseScale()
	panelScale.Scale = BASE_SCALE
end

OrigamiUI.SetScale = function(v)
	local s = tonumber(v)
	if not s then
		s = BASE_SCALE
	end
	panelScale.Scale = math.clamp(s, 0.2, 2)
end

OrigamiUI.SetBgTransparency = function(t)
	local v = math.clamp(tonumber(t) or 0.34, 0, 1)
	bgImage.ImageTransparency = v
end

OrigamiUI.SetImage = function(kind, url)
	local key = tostring(kind or "panel")
	local u = tostring(url or "")
	if key == "panel" or key == "both" then
		bgImage.Image = u
		IMAGES.Applied.panel = u
	end
	if key == "mini" or key == "both" then
		miniImage.Image = u
		chipIcon.Image = u
		IMAGES.Applied.mini = u
	end
	return true
end

OrigamiUI.ImageState = function()
	return {
		Panel = IMAGES.Applied.panel,
		Mini = IMAGES.Applied.mini,
		RepoAsset = IMAGES.Downloaded,
		Error = IMAGES.Error,
	}
end

OrigamiUI.ReloadImages = function()
	task.spawn(function()
		IMAGES.Downloaded = nil
		local repo = fetchRepoImage()
		local chain = { IMAGES.Asset, IMAGES.Fallback }
		if repo then
			chain = { repo, IMAGES.Asset, IMAGES.Fallback }
		end
		applyImageChain(bgImage, chain, "panel")
		applyImageChain(miniImage, chain, "mini")
		applyImageChain(chipIcon, chain, "chip")
	end)
end

OrigamiUI.WindUI = WindUI
OrigamiUI.Rayfield = Rayfield
OrigamiUI.Orion = Orion
OrigamiUI.Window = WindUI:CreateWindow()

-- ======================== 演示页面 ========================
local function BuildDemo()
	local home = CreateTabEx("主页")
	CreateParagraph(home, "OrigamiUI v6",
		"背景图与图标：先试仓库 bg.jpg，读不到自动退 Roblox 资源图。所有动画由 TweenService 驱动，没有任何逐帧循环。")
	CreateButton(home, "弹一条通知", function()
		Notify({ Title = "OrigamiUI", Content = "通知系统正常，点击可立刻关闭。", Duration = 2.6 })
	end, "自绘卡片，不依赖 SetCore")
	CreateToggle(home, "示例开关", true, function(v)
		Notify({ Title = "开关", Content = v and "已开启" or "已关闭", Duration = 1.6 })
	end, "开关滑动也是 Tween 补间")
	CreateSlider(home, "示例滑条", 0, 100, 42, function() end, "%")
	CreateButton(home, "打开确认框", function()
		Dialog({
			Title = "确认执行？",
			Content = "这里是通用对话框：标题、正文、按钮文字、回调都能自定义。",
			ConfirmText = "执行",
			OnConfirm = function()
				Notify({ Title = "已执行", Content = "OnConfirm 回调触发", Duration = 2 })
			end,
		})
	end)

	local ctrl = CreateTabEx("控件")
	CreateSection(ctrl, "输入类")
	CreateInput(ctrl, "单行输入", "", function(v)
		Notify({ Content = "输入：" .. tostring(v), Title = false, Duration = 1.6 })
	end)
	CreateTextArea(ctrl, "多行输入", "")
	CreateDropdown(ctrl, "下拉单选", { "甲", "乙", "丙" }, "甲", function(v)
		Notify({ Content = "选中 " .. tostring(v), Title = false, Duration = 1.4 })
	end)
	CreateMultiDropdown(ctrl, "下拉多选", { "一", "二", "三", "四" }, { "一" }, function(list)
		Notify({ Content = "共 " .. tostring(#list) .. " 项", Title = false, Duration = 1.4 })
	end)
	CreateSegment(ctrl, "分段选择", { "低", "中", "高" }, "中")
	CreateSection(ctrl, "数值与外观")
	CreateSlider(ctrl, "带小数滑条", 0, 1, 0.35, nil, "", 0.05)
	CreateProgress(ctrl, "进度条", 62)
	CreateColorPicker(ctrl, "颜色选择", COLOR.Accent)
	CreateKeybind(ctrl, "按键绑定", Enum.KeyCode.RightControl, function(key, name)
		Notify({ Content = "绑定：" .. tostring(name), Title = false, Duration = 1.4 })
	end)

	local about = CreateTabEx("关于")
	CreateImage(about, IMAGES.Asset, 96, "当前面板图（可运行时替换）")
	CreateLabel(about, "接口一览",
		"CreateTab / Button / Toggle / Slider / Keybind / Dropdown / MultiDropdown / Input / TextArea / "
		.. "Segment / Progress / ColorPicker / Section / Label / Paragraph / Image / Spacer / "
		.. "Notify / Dialog / SetAccent / SetTheme / SetPanelSize / SetScale / SetImage")
	CreateButton(about, "重新加载图片", function()
		OrigamiUI.ReloadImages()
		Notify({ Title = "图片", Content = "已重新解析仓库图与资源图", Duration = 1.8 })
	end)
	CreateSpacer(about, 6)

	return true
end

OrigamiUI.BuildDemo = BuildDemo

-- ======================== 启动 ========================
task.spawn(function()
	local ok, err = pcall(function()
		resolveImages(bgImage, miniImage)
	end)
	if not ok then
		warn("[OrigamiUI] 图片解析失败: " .. tostring(err))
	end
	pcall(function()
		applyImageChain(chipIcon, { IMAGES.Asset, IMAGES.Fallback }, "chip")
	end)
end)

if CONFIG.AutoDemo ~= false then
	pcall(BuildDemo)
end

if CONFIG.StartVisible then
	openWindow()
end

if CONFIG.CloseKey then
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		if input.KeyCode == CONFIG.CloseKey then
			OrigamiUI.Toggle()
		end
	end)
end

_G.OrigamiUI = OrigamiUI

return OrigamiUI