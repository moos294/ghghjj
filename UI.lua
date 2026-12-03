--[[
================================================================
  OrigamiUI Lite  v4  ·  毛玻璃 UI 框架（可调用的控件库）
----------------------------------------------------------------
  外观部分完全保留：
    背景图 / 毛玻璃小方块 / 拖动 / 缩放动画 / 呼吸描边 /
    旋转渐变 / 色彩流光 / 扫光 / 涟漪 / 二次确认关闭

  v4 改动：
    · 删除原来的 5 个静态占位行
    · 内容区改为双栏：左侧 Tab 栏 + 右侧内容页
    · 暴露接口：CreateTab / CreateButton / CreateToggle /
                CreateDropdown / CreateInput / CreateParagraph
    · 文件末尾 return 一个表，供主脚本调用

  用法（主脚本）：
    local UI = loadstring(readfile("/sdcard/Download/OrigamiUI_Lite.lua"))()
    local tab = UI.CreateTab("主页")
    UI.CreateButton(tab, "点我", function() print("clicked") end)

  或者把本文件做成 ModuleScript，然后 require 它。
================================================================
]]

--!nolint

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

-- ======================== 配置区 ========================
local CONFIG = {
	BgImage = "rbxasset://b33a43199a0a3f7d776cac641182db83/bg.jpg",

	Title    = "ORIGAMI",
	Subtitle = "BUILD TOOL",

	PanelSize   = UDim2.fromOffset(440, 300),
	PanelCorner = 12,

	-- 双栏尺寸
	TabBarWidth = 96,
	TabBarX     = 10,
	TabItemH    = 30,   -- Tab 按钮高度
	ContentGap  = 12,   -- 左栏与右栏之间的间距

	-- 缩小后的玻璃方块
	MiniSize       = 48,
	MiniCorner     = 17,
	MiniIconScale  = 0.60,
	MiniIconCorner = 11,
	MiniPos        = UDim2.fromScale(0.5, 0.5),

	OpenTime      = 0.32,
	MiniTime      = 0.24,
	OpenFromScale = 0.82,
	StartOpen     = true,

	DragThreshold = 5,

	-- 特效开关
	FxRing     = true,
	FxBreathe  = true,
	FxCCTint   = true,
	FxSweep    = true,
	FxRipple   = true,
	FxRowIntro = true,

	SweepDelay = 3.8,

	-- 图片双样式：面板走仓库图，小方块走 Roblox 资源图
	ImagePanelStyle = "repo",
	ImageMiniStyle = "asset",
	ImageLoadTimeout = 3.5,
	-- 界面刷新频率（Hz），越低越省电
	UiTickRate = 16,
}

local COLOR = {
	Panel   = Color3.fromRGB(22, 23, 28),
	Panel2  = Color3.fromRGB(34, 36, 44),
	Text    = Color3.fromRGB(238, 240, 246),
	TextDim = Color3.fromRGB(146, 152, 168),
	Accent  = Color3.fromRGB(96, 165, 250),
	Accent2 = Color3.fromRGB(180, 120, 255),
	Stroke  = Color3.fromRGB(255, 255, 255),
	Danger  = Color3.fromRGB(255, 92, 92),
	Glass   = Color3.fromRGB(198, 214, 255),
	Sunken  = Color3.fromRGB(14, 15, 19),
}

-- ======================== 图片：双样式 + 双源回退 ========================
-- 顺序：先试仓库 raw 图（HttpGet 下载 → writefile → getcustomasset）
--       失败再退 Roblox 已上传资源 rbxassetid://76679786933932
--       最后退客户端内置占位图
-- 所有执行器函数都用 pcall 探测，缺 writefile/getcustomasset 也不会报错，只会静默回退
local IMAGES = {
	RepoRaw = "https://raw.githubusercontent.com/moos294/ghghjj/main/bg.jpg",
	RepoCDN = "https://cdn.jsdelivr.net/gh/moos294/ghghjj@main/bg.jpg",
	Asset = "rbxassetid://76679786933932",
	Fallback = "rbxasset://b33a43199a0a3f7d776cac641182db83/bg.jpg",
	CacheName = "origami_bg.jpg",
	PanelStyle = "repo",
	MiniStyle = "asset",
	Downloaded = nil,
	DownloadErr = nil,
	Applied = { panel = "pending", mini = "pending" },
	Targets = { panel = nil, mini = nil },
}

IMAGES.PanelStyle = CONFIG.ImagePanelStyle or IMAGES.PanelStyle
IMAGES.MiniStyle = CONFIG.ImageMiniStyle or IMAGES.MiniStyle

-- 窗口级事件钩子（放到这里是为了 openPanel 定义时就能引用）
local HOOKS = { open = nil, close = nil, mini = nil, restore = nil }

local function safeGlobal(name)
	local ok, v = pcall(function()
		return rawget(_G, name)
	end)
	if ok then
		return v
	end
	return nil
end

local function safeHttpGet(url)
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

	local okReq, req = pcall(function()
		return game:HttpGet(url)
	end)
	if okReq and type(req) == "string" and #req > 512 then
		return req
	end

	return nil
end

local function looksLikeImage(data)
	if type(data) ~= "string" or #data < 512 then
		return false
	end
	local b1, b2, b3, b4 = string.byte(data, 1, 4)
	if b1 == 255 and b2 == 216 then
		return true -- jpg
	end
	if b1 == 137 and b2 == 80 and b3 == 78 and b4 == 71 then
		return true -- png
	end
	if b1 == 71 and b2 == 73 and b3 == 70 then
		return true -- gif
	end
	if b1 == 82 and b2 == 73 and b3 == 70 and b4 == 70 then
		return true -- webp
	end
	return false
end

local function toCustomAsset(data, name)
	local writeFn = safeGlobal("writefile") or safeGlobal("write_file")
	local assetFn = safeGlobal("getcustomasset")

	if type(writeFn) ~= "function" or type(assetFn) ~= "function" then
		return nil, "缺少 writefile / getcustomasset"
	end

	local okWrite, errWrite = pcall(writeFn, name, data)
	if not okWrite then
		return nil, "writefile 失败: " .. tostring(errWrite)
	end

	local candidates = { name, "/" .. name, (name:gsub("^/+", "")) }
	for _, path in ipairs(candidates) do
		local okAsset, res = pcall(assetFn, path)
		if okAsset and type(res) == "string" and res ~= "" then
			return res
		end
	end

	return nil, "getcustomasset 失败"
end

local function downloadRepoImage()
	if IMAGES.Downloaded then
		return IMAGES.Downloaded
	end

	for _, url in ipairs({ IMAGES.RepoRaw, IMAGES.RepoCDN }) do
		local data = safeHttpGet(url)
		if data and looksLikeImage(data) then
			local asset, err = toCustomAsset(data, IMAGES.CacheName)
			if asset then
				IMAGES.Downloaded = asset
				IMAGES.DownloadErr = nil
				return asset
			end
			IMAGES.DownloadErr = err
		elseif data then
			IMAGES.DownloadErr = "返回内容不是图片（可能 404 或 HTML）"
		else
			IMAGES.DownloadErr = "HttpGet 不可用或下载失败"
		end
	end

	return nil
end

local function buildChain(style)
	local chain = {}
	if style == "repo" then
		local repo = downloadRepoImage()
		if repo then
			table.insert(chain, repo)
		end
		table.insert(chain, IMAGES.Asset)
	else
		table.insert(chain, IMAGES.Asset)
		local repo = downloadRepoImage()
		if repo then
			table.insert(chain, repo)
		end
	end
	table.insert(chain, IMAGES.Fallback)
	return chain
end

-- 依次尝试链上的图，用 IsLoaded 校验是否真的显示出来，加载不出来才换下一个
local function applyChain(label, chain, tag)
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
			local timeout = tonumber(CONFIG.ImageLoadTimeout) or 3.5
			local waited = 0

			while waited < timeout do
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

local function reloadImages(panelLabel, miniLabel)
	if panelLabel then
		IMAGES.Targets.panel = panelLabel
	end
	if miniLabel then
		IMAGES.Targets.mini = miniLabel
	end

	if IMAGES.Targets.panel then
		applyChain(IMAGES.Targets.panel, buildChain(IMAGES.PanelStyle), "panel")
	end
	if IMAGES.Targets.mini then
		applyChain(IMAGES.Targets.mini, buildChain(IMAGES.MiniStyle), "mini")
	end
end

-- ======================== 小工具 ========================
local function new(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do
		o[k] = v
	end
	if parent then
		o.Parent = parent
	end
	return o
end

local function corner(parent, radius)
	return new("UICorner", { CornerRadius = UDim.new(0, radius) }, parent)
end

local function tween(obj, time, props, style, dir)
	local info = TweenInfo.new(time, style or Enum.EasingStyle.Quint, dir or Enum.EasingDirection.Out)
	local t = TweenService:Create(obj, info, props)
	t:Play()
	return t
end

-- ======================== 根容器 ========================
local gui = new("ScreenGui", {
	Name = "OrigamiUI",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	DisplayOrder = 999,
	Parent = playerGui,
})

local vp = workspace.CurrentCamera.ViewportSize
local BASE_SCALE = math.clamp(math.min(
	1,
	(vp.X - 40) / CONFIG.PanelSize.X.Offset,
	(vp.Y - 40) / CONFIG.PanelSize.Y.Offset
), 0.45, 1)

-- ======================== 主面板 ========================
local panel = new("CanvasGroup", {
	Name = "Panel",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = CONFIG.PanelSize,
	BackgroundColor3 = COLOR.Panel,
	BackgroundTransparency = 0.06,
	BorderSizePixel = 0,
	ClipsDescendants = true,
	GroupTransparency = 1,
	Visible = false,
	Parent = gui,
})
corner(panel, CONFIG.PanelCorner)

local panelScale = new("UIScale", { Scale = BASE_SCALE * CONFIG.OpenFromScale }, panel)

local panelStroke = new("UIStroke", {
	Color = COLOR.Stroke,
	Transparency = 0.9,
	Thickness = 1,
	ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
}, panel)

local bg = new("ImageLabel", {
	Name = "Bg",
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	Image = CONFIG.BgImage,
	ScaleType = Enum.ScaleType.Crop,
	ZIndex = 1,
}, panel)
corner(bg, CONFIG.PanelCorner)

local tint = new("Frame", {
	Name = "Tint",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(1, 1, 1),
	BorderSizePixel = 0,
	ZIndex = 2,
}, panel)
corner(tint, CONFIG.PanelCorner)

local tintGrad = new("UIGradient", {
	Rotation = 0,
	Transparency = NumberSequence.new(0.9),
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, COLOR.Accent),
		ColorSequenceKeypoint.new(0.5, COLOR.Accent2),
		ColorSequenceKeypoint.new(1.0, COLOR.Accent),
	}),
}, tint)

if CONFIG.FxCCTint then
	TweenService:Create(
		tintGrad,
		TweenInfo.new(14, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1),
		{ Rotation = 360 }
	):Play()
end

local dim = new("Frame", {
	Name = "Dim",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BackgroundTransparency = 0.36,
	BorderSizePixel = 0,
	ZIndex = 3,
}, panel)
corner(dim, CONFIG.PanelCorner)

local glowTop = new("Frame", {
	Name = "GlowTop",
	Size = UDim2.new(1, 0, 0, 96),
	BackgroundColor3 = Color3.fromRGB(255, 255, 255),
	BackgroundTransparency = 0.94,
	BorderSizePixel = 0,
	ZIndex = 3,
}, panel)
corner(glowTop, CONFIG.PanelCorner)
new("UIGradient", {
	Rotation = 90,
	Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(1, 1),
	}),
}, glowTop)

-- 外框旋转渐变
local panelRingHost = new("Frame", {
	Name = "PanelRingHost",
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	ZIndex = 8,
}, panel)
corner(panelRingHost, CONFIG.PanelCorner)

local panelRingStroke = new("UIStroke", {
	Thickness = 1.5,
	Transparency = 0.55,
	ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
}, panelRingHost)

local panelRingGrad = new("UIGradient", {
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.00, COLOR.Accent),
		ColorSequenceKeypoint.new(0.50, COLOR.Accent2),
		ColorSequenceKeypoint.new(1.00, COLOR.Accent),
	}),
}, panelRingStroke)

if CONFIG.FxRing then
	TweenService:Create(
		panelRingGrad,
		TweenInfo.new(6.5, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1),
		{ Rotation = 360 }
	):Play()
end

-- 周期性扫光
local sweep = new("Frame", {
	Name = "Sweep",
	Size = UDim2.new(0.34, 0, 1.5, 0),
	Position = UDim2.fromScale(-0.7, -0.25),
	Rotation = 16,
	BackgroundColor3 = Color3.new(1, 1, 1),
	BackgroundTransparency = 0.55,
	BorderSizePixel = 0,
	ZIndex = 9,
}, panel)

new("UIGradient", {
	Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 1),
		NumberSequenceKeypoint.new(0.5, 0.4),
		NumberSequenceKeypoint.new(1.0, 1),
	}),
}, sweep)

if CONFIG.FxSweep then
	TweenService:Create(
		sweep,
		TweenInfo.new(1.5, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1, false, CONFIG.SweepDelay),
		{ Position = UDim2.fromScale(1.4, -0.25) }
	):Play()
end

local shimmer = new("Frame", {
	Name = "Shimmer",
	Size = UDim2.new(0.15, 0, 1.9, 0),
	Position = UDim2.fromScale(-0.55, -0.45),
	Rotation = 28,
	BackgroundColor3 = Color3.new(1, 1, 1),
	BackgroundTransparency = 0.62,
	BorderSizePixel = 0,
	ZIndex = 13,
}, panel)

new("UIGradient", {
	Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.00, 1),
		NumberSequenceKeypoint.new(0.40, 0.86),
		NumberSequenceKeypoint.new(0.50, 0.22),
		NumberSequenceKeypoint.new(0.60, 0.86),
		NumberSequenceKeypoint.new(1.00, 1),
	}),
}, shimmer)

TweenService:Create(
	shimmer,
	TweenInfo.new(1.15, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut, -1, false, 6.5),
	{ Position = UDim2.fromScale(1.65, -0.45) }
):Play()

-- ======================== 标题栏 ========================
local titleBar = new("Frame", {
	Name = "TitleBar",
	Size = UDim2.new(1, 0, 0, 44),
	BackgroundTransparency = 1,
	ZIndex = 4,
}, panel)

local titleLabel = new("TextLabel", {
	Position = UDim2.fromOffset(16, 8),
	Size = UDim2.new(1, -120, 0, 18),
	BackgroundTransparency = 1,
	Font = Enum.Font.GothamBold,
	Text = CONFIG.Title,
	TextSize = 14,
	TextColor3 = COLOR.Text,
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 5,
}, titleBar)

new("TextLabel", {
	Position = UDim2.fromOffset(16, 25),
	Size = UDim2.new(1, -120, 0, 14),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	Text = CONFIG.Subtitle,
	TextSize = 10,
	TextColor3 = COLOR.TextDim,
	TextXAlignment = Enum.TextXAlignment.Left,
	ZIndex = 5,
}, titleBar)

local titleLine = new("Frame", {
	Position = UDim2.fromOffset(0, 43),
	Size = UDim2.new(1, 0, 0, 1),
	BackgroundColor3 = COLOR.Stroke,
	BackgroundTransparency = 0.9,
	BorderSizePixel = 0,
	ZIndex = 4,
}, panel)
new("UIGradient", {
	Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.5, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	}),
}, titleLine)

-- ---------------- 最小化按钮 ----------------
local btnMin = new("TextButton", {
	Name = "BtnMin",
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -46, 0, 22),
	Size = UDim2.fromOffset(26, 26),
	BackgroundColor3 = Color3.fromRGB(255, 255, 255),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	AutoButtonColor = false,
	Text = "",
	ZIndex = 10,
	Parent = titleBar,
})
corner(btnMin, 8)

local minLine = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(11, 2),
	BackgroundColor3 = COLOR.TextDim,
	BorderSizePixel = 0,
	ZIndex = 11,
}, btnMin)
corner(minLine, 2)

-- ---------------- 关闭按钮：红色叉号 ----------------
local btnClose = new("TextButton", {
	Name = "BtnClose",
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -14, 0, 22),
	Size = UDim2.fromOffset(26, 26),
	BackgroundColor3 = Color3.fromRGB(255, 92, 92),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	AutoButtonColor = false,
	Text = "",
	ZIndex = 10,
	Parent = titleBar,
})
corner(btnClose, 8)

local crossColor = COLOR.Danger
local crossA = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(10, 2),
	BackgroundColor3 = crossColor,
	BorderSizePixel = 0,
	Rotation = 45,
	ZIndex = 11,
}, btnClose)
corner(crossA, 2)

local crossB = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(10, 2),
	BackgroundColor3 = crossColor,
	BorderSizePixel = 0,
	Rotation = -45,
	ZIndex = 11,
}, btnClose)
corner(crossB, 2)

btnMin.MouseEnter:Connect(function()
	tween(btnMin, 0.14, { BackgroundTransparency = 0.88 }, Enum.EasingStyle.Quad)
	minLine.BackgroundColor3 = COLOR.Text
end)
btnMin.MouseLeave:Connect(function()
	tween(btnMin, 0.14, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
	minLine.BackgroundColor3 = COLOR.TextDim
end)

btnClose.MouseEnter:Connect(function()
	tween(btnClose, 0.14, { BackgroundTransparency = 0.8 }, Enum.EasingStyle.Quad)
	crossA.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	crossB.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
end)
btnClose.MouseLeave:Connect(function()
	tween(btnClose, 0.14, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
	crossA.BackgroundColor3 = crossColor
	crossB.BackgroundColor3 = crossColor
end)

-- ============================================================
--  双栏布局：左侧 Tab 栏 + 右侧内容页
-- ============================================================
local CONTENT_Y = 52
local CONTENT_H = CONFIG.PanelSize.Y.Offset - CONTENT_Y - 10

local tabBar = new("ScrollingFrame", {
	Name = "TabBar",
	Position = UDim2.fromOffset(CONFIG.TabBarX, CONTENT_Y),
	Size = UDim2.new(0, CONFIG.TabBarWidth, 1, -(CONTENT_Y + 10)),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ScrollBarThickness = 0,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollingDirection = Enum.ScrollingDirection.Y,
	ZIndex = 4,
}, panel)

new("UIListLayout", {
	Padding = UDim.new(0, 4),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, tabBar)

new("UIPadding", {
	PaddingLeft = UDim.new(0, 2),
	PaddingRight = UDim.new(0, 2),
	PaddingTop = UDim.new(0, 2),
	PaddingBottom = UDim.new(0, 8),
}, tabBar)

-- 左右分隔竖线
local splitLine = new("Frame", {
	Position = UDim2.fromOffset(CONFIG.TabBarX + CONFIG.TabBarWidth + 3, CONTENT_Y + 2),
	Size = UDim2.new(0, 1, 1, -(CONTENT_Y + 16)),
	BackgroundColor3 = COLOR.Stroke,
	BackgroundTransparency = 0.88,
	BorderSizePixel = 0,
	ZIndex = 4,
}, panel)
new("UIGradient", {
	Rotation = 90,
	Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.5, 0.3),
		NumberSequenceKeypoint.new(1, 1),
	}),
}, splitLine)

-- 右侧内容容器
local contentHost = new("Frame", {
	Name = "ContentHost",
	Position = UDim2.fromOffset(CONFIG.TabBarX + CONFIG.TabBarWidth + CONFIG.ContentGap, CONTENT_Y),
	Size = UDim2.new(1, -(CONFIG.TabBarX + CONFIG.TabBarWidth + CONFIG.ContentGap + 10), 1, -(CONTENT_Y + 10)),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ClipsDescendants = false,
	ZIndex = 4,
}, panel)

-- ======================== 控件工具 ========================
local tabs = {}
local activeTab = nil
local currentMenu = nil

-- 行入场动画（对当前页所有行做轻微弹入）
local function playPageIntro(page)
	if not CONFIG.FxRowIntro or not page then
		return
	end
	local i = 0
	for _, child in ipairs(page:GetChildren()) do
		if child:IsA("Frame") and child.Visible then
			i += 1
			local sc = child:FindFirstChildOfClass("UIScale")
			if sc then
				sc.Scale = 0.92
				task.delay(i * 0.03, function()
					if page.Visible then
						tween(sc, 0.28, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
					end
				end)
			end
			if i >= 12 then
				break
			end
		end
	end
end

-- 关闭已打开的下拉菜单
local function closeMenu()
	if not currentMenu then
		return
	end
	local m = currentMenu
	currentMenu = nil
	local tw = tween(m, 0.14, { GroupTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	tw.Completed:Once(function()
		m.Visible = false
	end)
end

-- 切换 Tab
local function selectTab(tab)
	if activeTab == tab then
		return
	end
	closeMenu()

	local previous = activeTab
	activeTab = tab

	-- 只处理状态真的变了的 Tab：原来每次切页都遍历所有 Tab 建 3 个 Tween，Tab 一多就明显卡
	if previous and previous ~= tab then
		previous.Active = false
		previous.Page.Visible = false
		previous.Wrap.Visible = false
		tween(previous.Button, 0.2, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
		tween(previous.Label, 0.16, { TextColor3 = COLOR.TextDim }, Enum.EasingStyle.Quad)
		tween(previous.Indicator, 0.2, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
	end

	for _, t in ipairs(tabs) do
		if t ~= tab and t.Active then
			t.Active = false
			t.Page.Visible = false
			t.Wrap.Visible = false
			tween(t.Button, 0.2, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
			tween(t.Label, 0.16, { TextColor3 = COLOR.TextDim }, Enum.EasingStyle.Quad)
			tween(t.Indicator, 0.2, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
		end
	end

	tab.Active = true
	tab.Page.Visible = true
	tab.Wrap.Visible = true
	tab.WrapScale.Scale = 0.96
	tween(tab.WrapScale, 0.26, { Scale = 1 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	tween(tab.Button, 0.22, { BackgroundTransparency = 0.82 }, Enum.EasingStyle.Quad)
	tween(tab.Label, 0.18, { TextColor3 = COLOR.Text }, Enum.EasingStyle.Quad)
	tween(tab.Indicator, 0.22, { BackgroundTransparency = 0 }, Enum.EasingStyle.Quad)

	playPageIntro(tab.Page)
end

-- 创建一行（返回 row 与它的描边）
local function addRow(tab, height)
	tab.RowCount = (tab.RowCount or 0) + 1

	local row = new("Frame", {
		Name = "Row" .. tab.RowCount,
		Size = UDim2.new(1, -6, 0, height or 42),
		BackgroundColor3 = COLOR.Panel2,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		LayoutOrder = tab.RowCount,
		ZIndex = 5,
	}, tab.Page)
	corner(row, 8)

	new("UIScale", { Scale = 1 }, row)

	local stroke = new("UIStroke", {
		Color = COLOR.Stroke,
		Transparency = 1,
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, row)

	return row, stroke
end

-- 行左侧标题
local function addTitle(row, text, widthOffset)
	return new("TextLabel", {
		Position = UDim2.fromOffset(14, 0),
		Size = UDim2.new(1, -(widthOffset or 110), 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		Text = text,
		TextSize = 13,
		TextColor3 = COLOR.Text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 6,
	}, row)
end

-- 行悬停
local function hookHover(row, stroke, onEnter, onLeave)
	row.MouseEnter:Connect(function()
		tween(row, 0.16, { BackgroundTransparency = 0.08 }, Enum.EasingStyle.Quad)
		tween(stroke, 0.16, { Transparency = 0.9 }, Enum.EasingStyle.Quad)
		if onEnter then
			onEnter()
		end
	end)
	row.MouseLeave:Connect(function()
		tween(row, 0.16, { BackgroundTransparency = 0.25 }, Enum.EasingStyle.Quad)
		tween(stroke, 0.16, { Transparency = 1 }, Enum.EasingStyle.Quad)
		if onLeave then
			onLeave()
		end
	end)
end

-- 画一个 ">" 箭头（两条线，不依赖字体）
local function makeChevron(row, color)
	local wrap = new("Frame", {
		Name = "Chevron",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.fromOffset(8, 12),
		BackgroundTransparency = 1,
		ZIndex = 6,
	}, row)

	local l1 = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.25, 0.3),
		Size = UDim2.fromOffset(6, 1.5),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Rotation = 45,
		ZIndex = 7,
	}, wrap)
	corner(l1, 2)

	local l2 = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.25, 0.7),
		Size = UDim2.fromOffset(6, 1.5),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Rotation = -45,
		ZIndex = 7,
	}, wrap)
	corner(l2, 2)

	return { l1, l2 }
end

-- ============================================================
--  公开接口 1：CreateTab
-- ============================================================
local function CreateTab(title)
	local index = #tabs + 1

	local btn = new("TextButton", {
		Name = "Tab_" .. tostring(title),
		Size = UDim2.new(1, 0, 0, CONFIG.TabItemH),
		BackgroundColor3 = COLOR.Accent,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		LayoutOrder = index,
		ZIndex = 5,
		Parent = tabBar,
	})
	corner(btn, 7)

	local indicator = new("Frame", {
		Position = UDim2.fromOffset(4, 8),
		Size = UDim2.new(0, 3, 0, CONFIG.TabItemH - 16),
		BackgroundColor3 = COLOR.Accent,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 6,
	}, btn)
	corner(indicator, 2)

	local label = new("TextLabel", {
		Position = UDim2.fromOffset(14, 0),
		Size = UDim2.new(1, -18, 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		Text = tostring(title),
		TextSize = 12,
		TextColor3 = COLOR.TextDim,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 6,
	}, btn)

	-- 用普通 Frame 取代嵌套 CanvasGroup：少一层离屏纹理，切页不再整块重绘
	local pageWrap = new("Frame", {
		Name = "PageWrap_" .. tostring(title),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ClipsDescendants = false,
		Visible = false,
		ZIndex = 5,
		Parent = contentHost,
	})

	local pageWrapScale = new("UIScale", { Scale = 1 }, pageWrap)

	local page = new("ScrollingFrame", {
		Name = "Page_" .. tostring(title),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = COLOR.TextDim,
		ScrollBarImageTransparency = 0.5,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		Visible = true,
		ZIndex = 5,
		Parent = pageWrap,
	})

	new("UIListLayout", {
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, page)

	new("UIPadding", {
		PaddingRight = UDim.new(0, 6),
		PaddingBottom = UDim.new(0, 8),
	}, page)

	-- 页面滚动时收起下拉菜单，避免菜单与行错位
	page:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
		closeMenu()
	end)

	local tab = {
		Title = tostring(title),
		Button = btn,
		Label = label,
		Indicator = indicator,
		Page = page,
		Wrap = pageWrap,
		WrapScale = pageWrapScale,
		Active = false,
		RowCount = 0,
		Index = index,
	}
	tabs[index] = tab

	btn.MouseButton1Click:Connect(function()
		selectTab(tab)
	end)

	btn.MouseEnter:Connect(function()
		if not tab.Active then
			tween(btn, 0.14, { BackgroundTransparency = 0.92 }, Enum.EasingStyle.Quad)
		end
	end)
	btn.MouseLeave:Connect(function()
		if not tab.Active then
			tween(btn, 0.14, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
		end
	end)

	-- 第一个 Tab 自动选中
	if index == 1 then
		selectTab(tab)
	end

	return tab
end

-- ============================================================
--  公开接口 2：CreateButton
-- ============================================================
local function CreateButton(tab, title, callback)
	assert(tab and tab.Page, "CreateButton: 第一个参数必须是 CreateTab 返回的 tab")

	local row, stroke = addRow(tab, 42)
	addTitle(row, tostring(title))
	local chev = makeChevron(row, COLOR.TextDim)

	local hit = new("TextButton", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 8,
	}, row)
	corner(hit, 8)

	local sc = row:FindFirstChildOfClass("UIScale")

	hookHover(row, stroke, function()
		chev[1].BackgroundColor3 = COLOR.Text
		chev[2].BackgroundColor3 = COLOR.Text
	end, function()
		chev[1].BackgroundColor3 = COLOR.TextDim
		chev[2].BackgroundColor3 = COLOR.TextDim
	end)

	hit.MouseButton1Down:Connect(function()
		if sc then
			tween(sc, 0.08, { Scale = 0.97 }, Enum.EasingStyle.Quad)
		end
	end)
	hit.MouseButton1Up:Connect(function()
		if sc then
			tween(sc, 0.2, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		end
	end)

	hit.MouseButton1Click:Connect(function()
		if type(callback) == "function" then
			local ok, err = pcall(callback)
			if not ok then
				warn("[OrigamiUI] CreateButton 回调出错: " .. tostring(err))
			end
		end
	end)

	return {
		Row = row,
		SetTitle = function(t)
			row:FindFirstChildOfClass("TextLabel").Text = tostring(t)
		end,
		SetVisible = function(v)
			row.Visible = v
		end,
	}
end

-- ============================================================
--  公开接口 3：CreateToggle
-- ============================================================
local function CreateToggle(tab, title, default, callback)
	assert(tab and tab.Page, "CreateToggle: 第一个参数必须是 CreateTab 返回的 tab")

	local row, stroke = addRow(tab, 42)
	addTitle(row, tostring(title))

	local track = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.fromOffset(42, 22),
		BackgroundColor3 = COLOR.TextDim,
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
		ZIndex = 6,
	}, row)
	corner(track, 11)
	new("UIStroke", {
		Color = COLOR.Stroke,
		Transparency = 0.88,
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, track)

	local thumb = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 3, 0.5, 0),
		Size = UDim2.fromOffset(16, 16),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
		ZIndex = 7,
	}, track)
	corner(thumb, 8)

	local hit = new("TextButton", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 8,
	}, row)
	corner(hit, 8)

	hookHover(row, stroke)

	local value = default and true or false
	local ON_X = 42 - 16 - 3

	local function render(animate)
		local targetX = value and ON_X or 3
		local onColor = value and COLOR.Accent or COLOR.TextDim
		local onAlpha = value and 0.15 or 0.4
		if animate then
			tween(thumb, 0.22, { Position = UDim2.new(0, targetX, 0.5, 0) }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			tween(track, 0.2, { BackgroundColor3 = onColor, BackgroundTransparency = onAlpha }, Enum.EasingStyle.Quad)
		else
			thumb.Position = UDim2.new(0, targetX, 0.5, 0)
			track.BackgroundColor3 = onColor
			track.BackgroundTransparency = onAlpha
		end
	end

	render(false)

	hit.MouseButton1Click:Connect(function()
		value = not value
		render(true)
		if type(callback) == "function" then
			local ok, err = pcall(callback, value)
			if not ok then
				warn("[OrigamiUI] CreateToggle 回调出错: " .. tostring(err))
			end
		end
	end)

	return {
		Row = row,
		Get = function() return value end,
		Set = function(v)
			value = v and true or false
			render(true)
		end,
	}
end

-- ============================================================
--  公开接口 4：CreateDropdown
-- ============================================================
local function CreateDropdown(tab, title, options, default, callback)
	assert(tab and tab.Page, "CreateDropdown: 第一个参数必须是 CreateTab 返回的 tab")
	assert(type(options) == "table" and #options > 0, "CreateDropdown: options 必须是非空数组")

	local row, stroke = addRow(tab, 42)
	addTitle(row, tostring(title), 150)
	makeChevron(row, COLOR.TextDim)

	local valueLabel = new("TextLabel", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -28, 0.5, 0),
		Size = UDim2.fromOffset(100, 42),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = tostring(default or options[1]),
		TextSize = 12,
		TextColor3 = COLOR.Accent,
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
	corner(hit, 8)

	hookHover(row, stroke)

	local menu = new("CanvasGroup", {
		Name = "DropdownMenu",
		BackgroundColor3 = Color3.fromRGB(28, 30, 36),
		BackgroundTransparency = 0.02,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		GroupTransparency = 1,
		Visible = false,
		ZIndex = 30,
		Parent = panel,
	})
	corner(menu, 8)

	local menuStroke = new("UIStroke", {
		Color = COLOR.Accent,
		Transparency = 0.5,
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, menu)

	new("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0.00, COLOR.Accent),
			ColorSequenceKeypoint.new(0.50, COLOR.Accent2),
			ColorSequenceKeypoint.new(1.00, COLOR.Accent),
		}),
	}, menuStroke)

	local list = new("ScrollingFrame", {
		Name = "List",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = COLOR.Accent,
		ScrollBarImageTransparency = 0.35,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ElasticBehavior = Enum.ElasticBehavior.Never,
		ZIndex = 31,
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

	local itemButtons = {}
	local currentIndex = 1
	for i, opt in ipairs(options) do
		if tostring(opt) == tostring(default) then
			currentIndex = i
			break
		end
	end

	local function paintItems()
		for i, item in ipairs(itemButtons) do
			local on = (i == currentIndex)
			item.Text.TextColor3 = on and COLOR.Accent or COLOR.Text
			item.Dot.BackgroundTransparency = on and 0 or 1
		end
	end

	for i, opt in ipairs(options) do
		local item = new("TextButton", {
			Name = "Item" .. i,
			Size = UDim2.new(1, 0, 0, 26),
			BackgroundColor3 = COLOR.Accent,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			LayoutOrder = i,
			ZIndex = 32,
			Parent = list,
		})
		corner(item, 6)

		local dot = new("Frame", {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromOffset(8, 13),
			Size = UDim2.fromOffset(3, 3),
			BackgroundColor3 = COLOR.Accent,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 22,
		}, item)
		corner(dot, 99)

		local txt = new("TextLabel", {
			Position = UDim2.fromOffset(18, 0),
			Size = UDim2.new(1, -24, 1, 0),
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			Text = tostring(opt),
			TextSize = 12,
			TextColor3 = COLOR.Text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 22,
		}, item)

		table.insert(itemButtons, { Button = item, Text = txt, Dot = dot })

		item.MouseEnter:Connect(function()
			tween(item, 0.12, { BackgroundTransparency = 0.86 }, Enum.EasingStyle.Quad)
		end)
		item.MouseLeave:Connect(function()
			tween(item, 0.12, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
		end)

		item.MouseButton1Click:Connect(function()
			currentIndex = i
			valueLabel.Text = tostring(opt)
			paintItems()
			closeMenu()
			if type(callback) == "function" then
				local ok, err = pcall(callback, opt, i)
				if not ok then
					warn("[OrigamiUI] CreateDropdown 回调出错: " .. tostring(err))
				end
			end
		end)
	end

	paintItems()

	local function openMenu()
		local s = panelScale.Scale
		local itemH = 26
		local gap = 2
		local padY = 8
		local maxH = 150
		local panelH = CONFIG.PanelSize.Y.Offset

		local rawH = #options * itemH + (#options - 1) * gap + padY
		local rowAbs = row.AbsolutePosition
		local rowSize = row.AbsoluteSize
		local pAbs = panel.AbsolutePosition

		local rowTop = (rowAbs.Y - pAbs.Y) / s
		local rowBottom = rowTop + rowSize.Y / s
		local localX = (rowAbs.X - pAbs.X) / s
		local localW = rowSize.X / s

		local spaceBelow = panelH - rowBottom - 8
		local spaceAbove = rowTop - 8

		local h = math.min(rawH, maxH, math.max(spaceBelow, spaceAbove))
		h = math.max(h, math.min(rawH, 60))

		local y
		if spaceBelow >= h then
			y = rowBottom + 4
		elseif spaceAbove >= h then
			y = rowTop - h - 4
		else
			y = rowBottom + 4
		end
		y = math.clamp(y, 4, math.max(4, panelH - h - 4))

		list.ScrollBarThickness = (rawH > h) and 3 or 0
		list.CanvasPosition = Vector2.new(0, 0)

		menu.Position = UDim2.fromOffset(localX, y)
		menu.Size = UDim2.fromOffset(localW, h)
		menu.Visible = true
		menu.GroupTransparency = 1
		tween(menu, 0.18, { GroupTransparency = 0 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	end

	hit.MouseButton1Click:Connect(function()
		if currentMenu == menu then
			closeMenu()
			return
		end
		closeMenu()
		currentMenu = menu
		openMenu()
	end)

	return {
		Row = row,
		Get = function() return options[currentIndex], currentIndex end,
		Set = function(v)
			for i, opt in ipairs(options) do
				if tostring(opt) == tostring(v) then
					currentIndex = i
					valueLabel.Text = tostring(opt)
					paintItems()
					return
				end
			end
		end,
		Close = closeMenu,
	}
end

-- ============================================================
--  公开接口 5：CreateInput
-- ============================================================
local function CreateInput(tab, title, default, callback)
	assert(tab and tab.Page, "CreateInput: 第一个参数必须是 CreateTab 返回的 tab")

	local row, stroke = addRow(tab, 42)
	addTitle(row, tostring(title), 180)

	local box = new("TextBox", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(150, 28),
		BackgroundColor3 = COLOR.Sunken,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		Font = Enum.Font.Gotham,
		Text = tostring(default or ""),
		PlaceholderText = "输入…",
		PlaceholderColor3 = COLOR.TextDim,
		TextSize = 12,
		TextColor3 = COLOR.Text,
		TextXAlignment = Enum.TextXAlignment.Left,
		ClearTextOnFocus = false,
		ZIndex = 6,
	}, row)
	corner(box, 6)

	new("UIPadding", {
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 8),
	}, box)

	local boxStroke = new("UIStroke", {
		Color = COLOR.Accent,
		Transparency = 0.9,
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, box)

	hookHover(row, stroke)

	box.Focused:Connect(function()
		tween(boxStroke, 0.16, { Transparency = 0.2 }, Enum.EasingStyle.Quad)
	end)
	box.FocusLost:Connect(function(enterPressed)
		tween(boxStroke, 0.16, { Transparency = 0.9 }, Enum.EasingStyle.Quad)
		if type(callback) == "function" then
			local ok, err = pcall(callback, box.Text, enterPressed)
			if not ok then
				warn("[OrigamiUI] CreateInput 回调出错: " .. tostring(err))
			end
		end
	end)

	return {
		Row = row,
		TextBox = box,
		Get = function() return box.Text end,
		Set = function(v) box.Text = tostring(v or "") end,
	}
end

-- ============================================================
--  公开接口 6：CreateParagraph
-- ============================================================
local function CreateParagraph(tab, title, desc)
	assert(tab and tab.Page, "CreateParagraph: 第一个参数必须是 CreateTab 返回的 tab")

	local hasDesc = (desc ~= nil and tostring(desc) ~= "")
	local row = addRow(tab, hasDesc and 56 or 28)
	row.BackgroundTransparency = 1 -- 段落不要底板

	local stroke = row:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Transparency = 1
	end

	local label = new("TextLabel", {
		Position = UDim2.fromOffset(6, hasDesc and 2 or 4),
		Size = UDim2.new(1, -12, 0, 16),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		Text = tostring(title or ""),
		TextSize = 13,
		TextColor3 = COLOR.Text,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 6,
	}, row)

	local descLabel = nil
	if hasDesc then
		descLabel = new("TextLabel", {
			Position = UDim2.fromOffset(6, 21),
			Size = UDim2.new(1, -12, 0, 32),
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			Text = tostring(desc),
			TextSize = 11,
			TextColor3 = COLOR.TextDim,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextWrapped = true,
			ZIndex = 6,
		}, row)
	end

	return {
		Row = row,
		SetTitle = function(t) label.Text = tostring(t) end,
		SetDesc = function(t)
			if descLabel then
				descLabel.Text = tostring(t)
			end
		end,
	}
end

-- ============================================================
--  缩小后的毛玻璃方块（外观保留）
-- ============================================================
local mini = new("Frame", {
	Name = "Mini",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = CONFIG.MiniPos,
	Size = UDim2.fromOffset(CONFIG.MiniSize, CONFIG.MiniSize),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Visible = false,
	Parent = gui,
})

local miniScale = new("UIScale", { Scale = 0.55 }, mini)

local hover = new("Frame", {
	Name = "Hover",
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
}, mini)
local hoverScale = new("UIScale", { Scale = 1 }, hover)

local glass = new("Frame", {
	Name = "Glass",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = COLOR.Glass,
	BackgroundTransparency = 0.62,
	BorderSizePixel = 0,
	ClipsDescendants = true,
	ZIndex = 1,
}, hover)
corner(glass, CONFIG.MiniCorner)

math.randomseed(os.time())
for i = 1, 20 do
	local dot = new("Frame", {
		Name = "Grain" .. i,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(math.random(6, 94) / 100, math.random(6, 94) / 100),
		Size = UDim2.fromOffset(math.random(1, 2), math.random(1, 2)),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.82 + math.random() * 0.12,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, glass)
	corner(dot, 2)
end

local sheen = new("Frame", {
	Name = "Sheen",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(1, 1, 1),
	BackgroundTransparency = 0.5,
	BorderSizePixel = 0,
	ZIndex = 3,
}, glass)
corner(sheen, CONFIG.MiniCorner)

local sheenGrad = new("UIGradient", {
	Rotation = 18,
	Offset = Vector2.new(-1.6, 0),
	Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.00, 1),
		NumberSequenceKeypoint.new(0.42, 0.70),
		NumberSequenceKeypoint.new(0.58, 0.70),
		NumberSequenceKeypoint.new(1.00, 1),
	}),
}, sheen)

TweenService:Create(
	sheenGrad,
	TweenInfo.new(2.8, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1),
	{ Offset = Vector2.new(1.6, 0) }
):Play()

new("UIStroke", {
	Color = Color3.new(1, 1, 1),
	Transparency = 0.72,
	Thickness = 1,
	ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
}, glass)

local glowHost = new("Frame", {
	Name = "GlowHost",
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	ZIndex = 4,
}, hover)
corner(glowHost, CONFIG.MiniCorner)
local glowStroke = new("UIStroke", {
	Color = COLOR.Accent,
	Thickness = 4,
	Transparency = 0.7,
	ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
}, glowHost)

local ringHost = new("Frame", {
	Name = "RingHost",
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	ZIndex = 5,
}, hover)
corner(ringHost, CONFIG.MiniCorner)
local ringStroke = new("UIStroke", {
	Thickness = 1.6,
	Transparency = 0.15,
	ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
}, ringHost)
local ringGrad = new("UIGradient", {
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.00, COLOR.Accent),
		ColorSequenceKeypoint.new(0.50, COLOR.Accent2),
		ColorSequenceKeypoint.new(1.00, COLOR.Accent),
	}),
}, ringStroke)

TweenService:Create(
	ringGrad,
	TweenInfo.new(3.2, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1),
	{ Rotation = 360 }
):Play()

local miniImg = new("ImageLabel", {
	Name = "Icon",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromScale(CONFIG.MiniIconScale, CONFIG.MiniIconScale),
	BackgroundTransparency = 1,
	Image = CONFIG.BgImage,
	ScaleType = Enum.ScaleType.Crop,
	ImageTransparency = 1,
	ZIndex = 6,
}, hover)
corner(miniImg, CONFIG.MiniIconCorner)
-- 面板背景 + 小方块图标：分别按各自的主样式解析（面板仓库优先 / 小方块资源优先）
task.spawn(function()
	task.wait(0.05)
	local ok, err = pcall(reloadImages, bg, miniImg)
	if not ok then
		warn("[OrigamiUI] 图片加载失败: " .. tostring(err))
		bg.Image = CONFIG.BgImage
		miniImg.Image = CONFIG.BgImage
	end
end)

local miniBtn = new("TextButton", {
	Name = "Click",
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	Text = "",
	AutoButtonColor = false,
	ZIndex = 7,
}, hover)
corner(miniBtn, CONFIG.MiniCorner)

local miniAlpha = Instance.new("NumberValue")
miniAlpha.Value = 0

local function applyMiniAlpha()
	local a = miniAlpha.Value
	glass.BackgroundTransparency = 0.62 + (1 - a) * 0.38
	miniImg.ImageTransparency = 1 - a
end
miniAlpha.Changed:Connect(applyMiniAlpha)
applyMiniAlpha()

local hovering = false

local function setHover(on)
	hovering = on
	tween(hoverScale, 0.18, { Scale = on and 1.08 or 1 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
end

miniBtn.MouseEnter:Connect(function() setHover(true) end)
miniBtn.MouseLeave:Connect(function() setHover(false) end)

-- ======================== 复活圆点 ========================
local revive = new("TextButton", {
	Name = "Revive",
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -12, 1, -12),
	Size = UDim2.fromOffset(14, 14),
	BackgroundColor3 = COLOR.Accent,
	BackgroundTransparency = 0.3,
	BorderSizePixel = 0,
	Text = "",
	AutoButtonColor = false,
	Visible = false,
	ZIndex = 30,
	Parent = gui,
})
corner(revive, 99)

-- ============================================================
--  二次确认关闭
-- ============================================================
local confirmOverlay = new("TextButton", {
	Name = "ConfirmOverlay",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Text = "",
	AutoButtonColor = false,
	Visible = false,
	ZIndex = 40,
	Parent = gui,
})

local confirm = new("CanvasGroup", {
	Name = "Confirm",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(264, 138),
	BackgroundColor3 = Color3.fromRGB(26, 27, 34),
	BackgroundTransparency = 0.04,
	BorderSizePixel = 0,
	ClipsDescendants = true,
	GroupTransparency = 1,
	Visible = false,
	ZIndex = 41,
	Parent = gui,
})
corner(confirm, 14)

local confirmScale = new("UIScale", { Scale = 0.86 }, confirm)

local confirmStroke = new("UIStroke", {
	Color = COLOR.Danger,
	Transparency = 0.72,
	Thickness = 1.2,
	ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
}, confirm)

local confirmRingHost = new("Frame", {
	Name = "ConfirmRingHost",
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	ZIndex = 45,
}, confirm)
corner(confirmRingHost, 14)

local confirmRingStroke = new("UIStroke", {
	Thickness = 1.4,
	Transparency = 0.5,
	ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
}, confirmRingHost)

local confirmRingGrad = new("UIGradient", {
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.00, COLOR.Danger),
		ColorSequenceKeypoint.new(0.50, Color3.fromRGB(255, 170, 90)),
		ColorSequenceKeypoint.new(1.00, COLOR.Danger),
	}),
}, confirmRingStroke)

TweenService:Create(
	confirmRingGrad,
	TweenInfo.new(3.6, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1),
	{ Rotation = 360 }
):Play()

local confirmGlow = new("Frame", {
	Size = UDim2.new(1, 0, 0, 70),
	BackgroundColor3 = COLOR.Danger,
	BackgroundTransparency = 0.92,
	BorderSizePixel = 0,
	ZIndex = 42,
}, confirm)
corner(confirmGlow, 14)
new("UIGradient", {
	Rotation = 90,
	Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(1, 1),
	}),
}, confirmGlow)

new("TextLabel", {
	Position = UDim2.fromOffset(0, 18),
	Size = UDim2.new(1, 0, 0, 20),
	BackgroundTransparency = 1,
	Font = Enum.Font.GothamBold,
	Text = "确认关闭面板？",
	TextSize = 15,
	TextColor3 = COLOR.Text,
	ZIndex = 43,
}, confirm)

new("TextLabel", {
	Position = UDim2.fromOffset(0, 40),
	Size = UDim2.new(1, 0, 0, 16),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	Text = "关闭后可点右下角小圆点重新唤出",
	TextSize = 10,
	TextColor3 = COLOR.TextDim,
	ZIndex = 43,
}, confirm)

local function makeDialogButton(text, baseColor, isRight)
	local btn = new("TextButton", {
		AnchorPoint = Vector2.new(isRight and 1 or 0, 1),
		Position = UDim2.new(isRight and 1 or 0, isRight and -14 or 14, 1, -16),
		Size = UDim2.fromOffset(114, 34),
		BackgroundColor3 = baseColor,
		BackgroundTransparency = 0.78,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = Enum.Font.GothamMedium,
		Text = text,
		TextSize = 13,
		TextColor3 = COLOR.Text,
		ZIndex = 44,
		Parent = confirm,
	})
	corner(btn, 9)

	local stroke = new("UIStroke", {
		Color = baseColor,
		Transparency = 0.45,
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, btn)

	local btnScale = new("UIScale", { Scale = 1 }, btn)

	btn.MouseEnter:Connect(function()
		tween(btn, 0.15, { BackgroundTransparency = 0.55 }, Enum.EasingStyle.Quad)
		tween(stroke, 0.15, { Transparency = 0.1 }, Enum.EasingStyle.Quad)
		tween(btnScale, 0.15, { Scale = 1.04 }, Enum.EasingStyle.Quint)
	end)
	btn.MouseLeave:Connect(function()
		tween(btn, 0.15, { BackgroundTransparency = 0.78 }, Enum.EasingStyle.Quad)
		tween(stroke, 0.15, { Transparency = 0.45 }, Enum.EasingStyle.Quad)
		tween(btnScale, 0.15, { Scale = 1 }, Enum.EasingStyle.Quint)
	end)
	btn.MouseButton1Down:Connect(function()
		tween(btnScale, 0.07, { Scale = 0.96 }, Enum.EasingStyle.Quad)
	end)
	btn.MouseButton1Up:Connect(function()
		tween(btnScale, 0.14, { Scale = 1.04 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	end)

	return btn
end

local btnWrong = makeDialogButton("点错了", Color3.fromRGB(120, 124, 140), false)
local btnSure  = makeDialogButton("确认关闭", COLOR.Danger, true)

local confirmOpen = false

local function showConfirm()
	if confirmOpen then
		return
	end
	confirmOpen = true
	closeMenu()

	confirmOverlay.Visible = true
	confirm.Visible = true

	confirmOverlay.BackgroundTransparency = 1
	confirm.GroupTransparency = 1
	confirmScale.Scale = 0.86

	tween(confirmOverlay, 0.22, { BackgroundTransparency = 0.45 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	tween(confirm, 0.22, { GroupTransparency = 0 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	tween(confirmScale, 0.32, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
end

local function hideConfirm(afterFn)
	if not confirmOpen then
		return
	end
	confirmOpen = false

	tween(confirmOverlay, 0.18, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	tween(confirm, 0.18, { GroupTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

	tween(confirmScale, 0.18, { Scale = 0.9 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In).Completed:Once(function()
		confirm.Visible = false
		confirmOverlay.Visible = false
		if afterFn then
			afterFn()
		end
	end)
end

-- ======================== 涟漪 ========================
local function playRipple()
	if not CONFIG.FxRipple then
		return
	end
	local r = new("Frame", {
		Name = "Ripple",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(140, 140),
		BackgroundTransparency = 1,
		ZIndex = 12,
	}, panel)
	corner(r, 99)

	local st = new("UIStroke", {
		Color = COLOR.Accent,
		Thickness = 2,
		Transparency = 0.35,
	}, r)

	local sc = new("UIScale", { Scale = 0.4 }, r)

	tween(sc, 0.85, { Scale = 3.4 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	tween(st, 0.85, { Transparency = 1 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out).Completed:Once(function()
		r:Destroy()
	end)
end

-- ======================== 心跳 ========================
local phase = 0
local tickAccum = 0
local TICK_STEP = 1 / math.clamp(CONFIG.UiTickRate or 16, 6, 60)

RunService.Heartbeat:Connect(function(dt)
	-- 限频：原来是 60Hz 每帧写三次描边透明度，移动端光这一项就吃掉不少帧
	tickAccum += dt
	if tickAccum < TICK_STEP then
		return
	end
	phase += tickAccum
	tickAccum = 0
	local s = (math.sin(phase * 2.4) + 1) * 0.5

	if mini.Visible then
		local a = miniAlpha.Value
		if a > 0.01 then
			local glowTarget, ringTarget
			if hovering then
				glowTarget = 0.24 + s * 0.28
				ringTarget = 0.00 + s * 0.12
			else
				glowTarget = 0.56 + s * 0.22
				ringTarget = 0.16 + s * 0.14
			end
			glowStroke.Transparency = 1 - (1 - glowTarget) * a
			ringStroke.Transparency = 1 - (1 - ringTarget) * a
		end
	end

	if CONFIG.FxBreathe and panel.Visible then
		panelStroke.Transparency = 0.86 + s * 0.1
	end

	if confirm.Visible then
		confirmStroke.Transparency = 0.55 + s * 0.3
	end
end)

-- ======================== 状态机 ========================
local state = "closed"

local function openPanel()
	state = "open"
	revive.Visible = false
	mini.Visible = false

	panel.Visible = true
	panelScale.Scale = BASE_SCALE * CONFIG.OpenFromScale
	panel.GroupTransparency = 1

	-- 缩放入场期间先关掉扫光/流光/渐变描边：大面积半透明帧在缩放时会被整块重绘，是掉帧主因
	sweep.Visible = false
	shimmer.Visible = false
	panelRingHost.Visible = false

	tween(panelScale, CONFIG.OpenTime, { Scale = BASE_SCALE }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	tween(panel, CONFIG.OpenTime, { GroupTransparency = 0 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out).Completed:Once(function()
		if state ~= "open" then
			return
		end
		sweep.Visible = CONFIG.FxSweep
		shimmer.Visible = true
		panelRingHost.Visible = true
	end)

	playRipple()
	playPageIntro(activeTab and activeTab.Page)

	if HOOKS.open then
		task.spawn(HOOKS.open)
	end
end

local function showMini()
	state = "mini"
	mini.Visible = true
	miniScale.Scale = 0.55
	hoverScale.Scale = 1
	hovering = false
	miniAlpha.Value = 0

	tween(miniScale, 0.34, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	tween(miniAlpha, 0.2, { Value = 1 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
end

local function toMini()
	if state ~= "open" then
		return
	end
	state = "mini"
	closeMenu()
	if HOOKS.mini then
		task.spawn(HOOKS.mini)
	end

	tween(panel, CONFIG.MiniTime, { GroupTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	local shrink = tween(panelScale, CONFIG.MiniTime, { Scale = BASE_SCALE * 0.14 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

	shrink.Completed:Once(function()
		if state ~= "mini" then
			return
		end
		panel.Visible = false
		showMini()
	end)
end

local function fromMini()
	if state ~= "mini" then
		return
	end
	state = "opening"
	if HOOKS.restore then
		task.spawn(HOOKS.restore)
	end

	tween(miniScale, 0.16, { Scale = 0.6 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	local fade = tween(miniAlpha, 0.16, { Value = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

	fade.Completed:Once(function()
		if state ~= "opening" then
			return
		end
		mini.Visible = false
		openPanel()
	end)
end

local function closeAll()
	if state == "closed" then
		return
	end
	state = "closed"

	confirmOpen = false
	confirm.Visible = false
	confirmOverlay.Visible = false
	closeMenu()

	if mini.Visible then
		tween(miniScale, 0.16, { Scale = 0.6 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		tween(miniAlpha, 0.16, { Value = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	end

	tween(panel, 0.2, { GroupTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	local fade = tween(panelScale, 0.2, { Scale = BASE_SCALE * 0.9 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

	fade.Completed:Once(function()
		if state ~= "closed" then
			return
		end
		panel.Visible = false
		mini.Visible = false
		if HOOKS.close then
			task.spawn(HOOKS.close)
		end
		revive.Visible = true
		revive.BackgroundTransparency = 1
		tween(revive, 0.3, { BackgroundTransparency = 0.3 }, Enum.EasingStyle.Quint)
	end)
end

-- ======================== 事件绑定 ========================
btnMin.MouseButton1Click:Connect(toMini)
btnClose.MouseButton1Click:Connect(showConfirm)
btnWrong.MouseButton1Click:Connect(function() hideConfirm(nil) end)
btnSure.MouseButton1Click:Connect(function() hideConfirm(closeAll) end)
confirmOverlay.MouseButton1Click:Connect(function() hideConfirm(nil) end)

revive.MouseButton1Click:Connect(function()
	revive.Visible = false
	openPanel()
end)

-- ============================================================
--  拖动系统（多指安全）
-- ============================================================
local panelDragInput = nil
local panelDragStart = nil
local panelStartPos = nil

local miniDragInput = nil
local miniDragStart = nil
local miniStartPos = nil
local miniMoved = false

local function insideButton(pos)
	for _, b in ipairs({ btnMin, btnClose }) do
		local ap, as = b.AbsolutePosition, b.AbsoluteSize
		if pos.X >= ap.X and pos.X <= ap.X + as.X and pos.Y >= ap.Y and pos.Y <= ap.Y + as.Y then
			return true
		end
	end
	return false
end

titleBar.InputBegan:Connect(function(input)
	if panelDragInput then
		return
	end
	if input.UserInputType ~= Enum.UserInputType.MouseButton1
		and input.UserInputType ~= Enum.UserInputType.Touch then
		return
	end
	if insideButton(input.Position) then
		return
	end
	closeMenu()
	panelDragInput = input
	panelDragStart = input.Position
	panelStartPos = panel.Position
end)

miniBtn.InputBegan:Connect(function(input)
	if miniDragInput then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		miniDragInput = input
		miniDragStart = input.Position
		miniStartPos = mini.Position
		miniMoved = false
	end
end)

UserInputService.InputChanged:Connect(function(input)
	if panelDragInput and input == panelDragInput then
		local d = input.Position - panelDragStart
		panel.Position = UDim2.new(
			panelStartPos.X.Scale, panelStartPos.X.Offset + d.X,
			panelStartPos.Y.Scale, panelStartPos.Y.Offset + d.Y
		)
		return
	end

	if miniDragInput and input == miniDragInput then
		local d = input.Position - miniDragStart
		if math.abs(d.X) > CONFIG.DragThreshold or math.abs(d.Y) > CONFIG.DragThreshold then
			miniMoved = true
		end
		mini.Position = UDim2.new(
			miniStartPos.X.Scale, miniStartPos.X.Offset + d.X,
			miniStartPos.Y.Scale, miniStartPos.Y.Offset + d.Y
		)
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if panelDragInput and input == panelDragInput then
		panelDragInput = nil
		panelDragStart = nil
		return
	end

	if miniDragInput and input == miniDragInput then
		miniDragInput = nil
		setHover(false)
		if not miniMoved then
			fromMini()
		end
		return
	end
end)

-- ======================== 热键兜底 ========================
UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.RightControl then
		if confirmOpen then
			hideConfirm(nil)
			return
		end
		if state == "closed" then
			revive.Visible = false
			openPanel()
		elseif state == "mini" then
			fromMini()
		elseif state == "open" then
			toMini()
		end
	end
end)

-- ======================== 开场 ========================
if CONFIG.StartOpen then
	task.wait(0.1)
	openPanel()
else
	showMini()
end

-- ============================================================
--  v5 新增控件（第一批）
--  全部只用 Roblox 原生 API：Instance / TweenService / UserInputService
--  不依赖 getgenv、syn.request、hookfunction 之类，注入器不支持也不会报错
-- ============================================================

local UIS = UserInputService

-- 主题色变更时，让已存在的控件跟着变色
local accentHooks = {}
local function onAccent(fn)
	table.insert(accentHooks, fn)
end

-- ------------------------------------------------------------
--  1. Slider 拖动条
--  用法：CreateSlider(tab, "音量", 0, 100, 50, function(v) print(v) end, "%", 1)
-- ------------------------------------------------------------
local function CreateSlider(tab, title, minValue, maxValue, defaultValue, callback, unitText, stepValue)
	assert(tab and tab.Page, "CreateSlider: 第一个参数必须是 CreateTab 返回的 tab")

	local lo = tonumber(minValue) or 0
	local hi = tonumber(maxValue) or 100
	if hi <= lo then
		hi = lo + 1
	end

	local step = tonumber(stepValue)
	if step and step <= 0 then
		step = nil
	end

	local suffix = unitText and tostring(unitText) or ""

	local row, stroke = addRow(tab, 48)
	addTitle(row, tostring(title), 130)

	local valueLabel = new("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 10),
		Size = UDim2.fromOffset(110, 14),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		Text = "",
		TextSize = 12,
		TextColor3 = COLOR.Accent,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 6,
	}, row)

	local track = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 14, 0, 32),
		Size = UDim2.new(1, -28, 0, 4),
		BackgroundColor3 = COLOR.Sunken,
		BackgroundTransparency = 0.1,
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

	local thumb = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(12, 12),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
		ZIndex = 8,
	}, track)
	corner(thumb, 6)
	new("UIStroke", {
		Color = COLOR.Accent,
		Transparency = 0.2,
		Thickness = 1.5,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, thumb)

	local hit = new("TextButton", {
		Position = UDim2.fromOffset(0, 20),
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 9,
	}, row)

	hookHover(row, stroke)

	local value = math.clamp(tonumber(defaultValue) or lo, lo, hi)
	local dragging = false

	local function formatValue(v)
		local shown = math.round(v * 100) / 100
		if shown % 1 == 0 then
			return tostring(math.floor(shown)) .. suffix
		end
		return tostring(shown) .. suffix
	end

	local function paint(fire)
		local ratio = (value - lo) / (hi - lo)
		-- 拖动时直接赋值，不用 Tween：拖动本来就是每帧更新，建 Tween 反而更卡
		fill.Size = UDim2.fromScale(ratio, 1)
		thumb.Position = UDim2.fromScale(ratio, 0.5)
		valueLabel.Text = formatValue(value)

		if fire and type(callback) == "function" then
			local ok, err = pcall(callback, value)
			if not ok then
				warn("[OrigamiUI] CreateSlider 回调出错: " .. tostring(err))
			end
		end
	end

	local function setValue(v)
		local num = math.clamp(tonumber(v) or lo, lo, hi)
		if step then
			num = lo + math.floor((num - lo) / step + 0.5) * step
			num = math.clamp(num, lo, hi)
		end
		value = num
	end

	local function fromScreenX(x)
		local ap, asz = track.AbsolutePosition, track.AbsoluteSize
		local w = math.max(asz.X, 1)
		local ratio = math.clamp((x - ap.X) / w, 0, 1)
		setValue(lo + (hi - lo) * ratio)
		paint(true)
	end

	hit.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			fromScreenX(input.Position.X)
		end
	end)

	UIS.InputChanged:Connect(function(input)
		if not dragging then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch then
			fromScreenX(input.Position.X)
		end
	end)

	UIS.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)

	paint(false)

	onAccent(function(c)
		fill.BackgroundColor3 = c
		valueLabel.TextColor3 = c
	end)

	return {
		Row = row,
		Get = function()
			return value
		end,
		Set = function(v, fire)
			setValue(v)
			paint(fire == true)
		end,
	}
end

-- ------------------------------------------------------------
--  2. Keybind 按键绑定
--  用法：CreateKeybind(tab, "开关面板", Enum.KeyCode.RightControl, function(key) end)
-- ------------------------------------------------------------
local function keyName(keyCode)
	if keyCode == nil then
		return "--"
	end
	local ok, s = pcall(function()
		return tostring(keyCode)
	end)
	if not ok or type(s) ~= "string" then
		return "--"
	end
	return (s:gsub("Enum.KeyCode.", ""))
end

local function CreateKeybind(tab, title, defaultKey, callback)
	assert(tab and tab.Page, "CreateKeybind: 第一个参数必须是 CreateTab 返回的 tab")

	local row, stroke = addRow(tab, 42)
	addTitle(row, tostring(title), 140)

	local box = new("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(94, 26),
		BackgroundColor3 = COLOR.Sunken,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = Enum.Font.GothamMedium,
		Text = "",
		TextSize = 11,
		TextColor3 = COLOR.Text,
		ZIndex = 6,
	}, row)
	corner(box, 6)

	local boxStroke = new("UIStroke", {
		Color = COLOR.Accent,
		Transparency = 0.85,
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, box)

	hookHover(row, stroke)

	local key = nil
	local waiting = false

	if defaultKey ~= nil and keyName(defaultKey) ~= "--" then
		key = defaultKey
	end

	local function paint()
		if waiting then
			box.Text = "按任意键…"
			box.TextColor3 = COLOR.Accent
			boxStroke.Transparency = 0.35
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

	UIS.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		if waiting then
			if input.KeyCode ~= Enum.KeyCode.Unknown then
				key = input.KeyCode
				waiting = false
				paint()
				if type(callback) == "function" then
					local ok, err = pcall(callback, key, keyName(key))
					if not ok then
						warn("[OrigamiUI] CreateKeybind 绑定回调出错: " .. tostring(err))
					end
				end
			end
			return
		end
		if key ~= nil and input.KeyCode == key then
			if type(callback) == "function" then
				local ok, err = pcall(callback, key, keyName(key), true)
				if not ok then
					warn("[OrigamiUI] CreateKeybind 触发回调出错: " .. tostring(err))
				end
			end
		end
	end)

	return {
		Row = row,
		Get = function()
			return key, keyName(key)
		end,
		Set = function(v)
			if v == nil then
				key = nil
			else
				key = v
			end
			waiting = false
			paint()
		end,
		IsWaiting = function()
			return waiting
		end,
	}
end

-- ------------------------------------------------------------
--  3. Divider 分组分隔
-- ------------------------------------------------------------
local function CreateDivider(tab, text)
	assert(tab and tab.Page, "CreateDivider: 第一个参数必须是 CreateTab 返回的 tab")

	tab.RowCount = (tab.RowCount or 0) + 1

	local row = new("Frame", {
		Name = "Divider" .. tab.RowCount,
		Size = UDim2.new(1, -6, 0, 24),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		LayoutOrder = tab.RowCount,
		ZIndex = 5,
	}, tab.Page)

	local line = nil
	local lbl = nil
	local hasText = (text ~= nil and tostring(text) ~= "")

	if hasText then
		lbl = new("TextLabel", {
			Position = UDim2.fromOffset(6, 0),
			Size = UDim2.new(1, -12, 1, 0),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold,
			Text = tostring(text),
			TextSize = 11,
			TextColor3 = COLOR.TextDim,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 6,
		}, row)
	else
		line = new("Frame", {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 6, 0.5, 0),
			Size = UDim2.new(1, -12, 0, 1),
			BackgroundColor3 = COLOR.Stroke,
			BackgroundTransparency = 0.86,
			BorderSizePixel = 0,
			ZIndex = 6,
		}, row)
	end

	return {
		Row = row,
		SetText = function(t)
			if lbl then
				lbl.Text = tostring(t or "")
			end
		end,
		SetVisible = function(v)
			row.Visible = v and true or false
		end,
	}
end

-- ------------------------------------------------------------
--  4. Label 纯文本（自动换行、自动高度）
-- ------------------------------------------------------------
local function CreateLabel(tab, text, desc)
	assert(tab and tab.Page, "CreateLabel: 第一个参数必须是 CreateTab 返回的 tab")

	tab.RowCount = (tab.RowCount or 0) + 1

	local row = new("Frame", {
		Name = "Label" .. tab.RowCount,
		Size = UDim2.new(1, -6, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		LayoutOrder = tab.RowCount,
		ZIndex = 5,
	}, tab.Page)

	new("UIListLayout", {
		Padding = UDim.new(0, 2),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, row)

	new("UIPadding", {
		PaddingTop = UDim.new(0, 2),
		PaddingBottom = UDim.new(0, 2),
		PaddingLeft = UDim.new(0, 6),
		PaddingRight = UDim.new(0, 12),
	}, row)

	local main = new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		Text = tostring(text or ""),
		TextSize = 12,
		TextColor3 = COLOR.Text,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		LayoutOrder = 1,
		ZIndex = 6,
	}, row)

	local sub = nil
	if desc ~= nil and tostring(desc) ~= "" then
		sub = new("TextLabel", {
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			Text = tostring(desc),
			TextSize = 11,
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
		SetText = function(t)
			main.Text = tostring(t or "")
		end,
		SetDesc = function(t)
			if sub then
				sub.Text = tostring(t or "")
			end
		end,
		SetVisible = function(v)
			row.Visible = v and true or false
		end,
	}
end

-- ------------------------------------------------------------
--  5. Image 图片行
-- ------------------------------------------------------------
local function CreateImage(tab, url, height, caption)
	assert(tab and tab.Page, "CreateImage: 第一个参数必须是 CreateTab 返回的 tab")

	local h = tonumber(height) or 96
	local row, stroke = addRow(tab, h)

	local img = new("ImageLabel", {
		Position = UDim2.fromOffset(6, 6),
		Size = UDim2.new(1, -12, 1, -12),
		BackgroundColor3 = COLOR.Sunken,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		Image = tostring(url or ""),
		ScaleType = Enum.ScaleType.Crop,
		ZIndex = 6,
	}, row)
	corner(img, 8)

	local cap = nil
	if caption ~= nil and tostring(caption) ~= "" then
		cap = new("TextLabel", {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 10, 1, -6),
			Size = UDim2.new(1, -20, 0, 14),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamMedium,
			Text = tostring(caption),
			TextSize = 11,
			TextColor3 = Color3.new(1, 1, 1),
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 7,
		}, row)
		cap.TextStrokeTransparency = 0.5
	end

	hookHover(row, stroke)

	return {
		Row = row,
		Image = img,
		Set = function(u)
			img.Image = tostring(u or "")
		end,
		SetCaption = function(t)
			if cap then
				cap.Text = tostring(t or "")
			end
		end,
	}
end

-- ------------------------------------------------------------
--  6. TextArea 多行输入
-- ------------------------------------------------------------
local function CreateTextArea(tab, title, default, callback)
	assert(tab and tab.Page, "CreateTextArea: 第一个参数必须是 CreateTab 返回的 tab")

	local row, stroke = addRow(tab, 92)

	new("TextLabel", {
		Position = UDim2.fromOffset(14, 8),
		Size = UDim2.new(1, -28, 0, 16),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		Text = tostring(title or ""),
		TextSize = 13,
		TextColor3 = COLOR.Text,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 6,
	}, row)

	local box = new("TextBox", {
		Position = UDim2.fromOffset(12, 28),
		Size = UDim2.new(1, -24, 1, -38),
		BackgroundColor3 = COLOR.Sunken,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		Font = Enum.Font.Gotham,
		Text = tostring(default or ""),
		PlaceholderText = "输入多行文本…",
		PlaceholderColor3 = COLOR.TextDim,
		TextSize = 12,
		TextColor3 = COLOR.Text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		MultiLine = true,
		ClearTextOnFocus = false,
		ZIndex = 6,
	}, row)
	corner(box, 6)

	new("UIPadding", {
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 8),
		PaddingTop = UDim.new(0, 6),
		PaddingBottom = UDim.new(0, 6),
	}, box)

	local boxStroke = new("UIStroke", {
		Color = COLOR.Accent,
		Transparency = 0.9,
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, box)

	hookHover(row, stroke)

	box.Focused:Connect(function()
		tween(boxStroke, 0.16, { Transparency = 0.2 }, Enum.EasingStyle.Quad)
	end)
	box.FocusLost:Connect(function(enterPressed)
		tween(boxStroke, 0.16, { Transparency = 0.9 }, Enum.EasingStyle.Quad)
		if type(callback) == "function" then
			local ok, err = pcall(callback, box.Text, enterPressed)
			if not ok then
				warn("[OrigamiUI] CreateTextArea 回调出错: " .. tostring(err))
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

-- ------------------------------------------------------------
--  7. Spacer 空白占位
-- ------------------------------------------------------------
local function CreateSpacer(tab, height)
	assert(tab and tab.Page, "CreateSpacer: 第一个参数必须是 CreateTab 返回的 tab")

	tab.RowCount = (tab.RowCount or 0) + 1

	local row = new("Frame", {
		Name = "Spacer" .. tab.RowCount,
		Size = UDim2.new(1, -6, 0, tonumber(height) or 8),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		LayoutOrder = tab.RowCount,
		ZIndex = 5,
	}, tab.Page)

	return {
		Row = row,
		SetHeight = function(h)
			row.Size = UDim2.new(1, -6, 0, tonumber(h) or 8)
		end,
	}
end

-- ------------------------------------------------------------
--  8. Progress 进度条
-- ------------------------------------------------------------
local function CreateProgress(tab, title, value, desc)
	assert(tab and tab.Page, "CreateProgress: 第一个参数必须是 CreateTab 返回的 tab")

	local row, stroke = addRow(tab, 46)
	addTitle(row, tostring(title), 110)

	local pctLabel = new("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 10),
		Size = UDim2.fromOffset(90, 14),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		Text = "0%",
		TextSize = 12,
		TextColor3 = COLOR.Accent,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 6,
	}, row)

	local track = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 14, 0, 32),
		Size = UDim2.new(1, -28, 0, 6),
		BackgroundColor3 = COLOR.Sunken,
		BackgroundTransparency = 0.1,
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

	hookHover(row, stroke)

	local function paint(v, text)
		local ratio = math.clamp((tonumber(v) or 0) / 100, 0, 1)
		fill.Size = UDim2.fromScale(ratio, 1)
		if text ~= nil then
			pctLabel.Text = tostring(text)
		else
			pctLabel.Text = tostring(math.floor(ratio * 100 + 0.5)) .. "%"
		end
	end

	paint(value, desc)

	onAccent(function(c)
		fill.BackgroundColor3 = c
		pctLabel.TextColor3 = c
	end)

	return {
		Row = row,
		Set = function(v, text)
			paint(v, text)
		end,
	}
end

-- ------------------------------------------------------------
--  9. Segment 分段选择器
-- ------------------------------------------------------------
local function CreateSegment(tab, title, options, default, callback)
	assert(tab and tab.Page, "CreateSegment: 第一个参数必须是 CreateTab 返回的 tab")
	assert(type(options) == "table" and #options > 0, "CreateSegment: options 必须是非空数组")

	local row, stroke = addRow(tab, 42)
	addTitle(row, tostring(title), 150)

	local n = #options
	local host = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(math.max(70, 30 * n + 6), 24),
		BackgroundColor3 = COLOR.Sunken,
		BackgroundTransparency = 0.35,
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
		if tostring(opt) == tostring(default) then
			current = i
			break
		end
	end

	local function paint()
		for i, b in ipairs(buttons) do
			local on = (i == current)
			b.Button.BackgroundTransparency = on and 0 or 1
			b.Label.TextColor3 = on and Color3.fromRGB(12, 13, 17) or COLOR.TextDim
		end
	end

	for i, opt in ipairs(options) do
		local b = new("TextButton", {
			Name = "Seg" .. i,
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
				local ok, err = pcall(callback, opt, i)
				if not ok then
					warn("[OrigamiUI] CreateSegment 回调出错: " .. tostring(err))
				end
			end
		end)
	end

	paint()

	onAccent(function(c)
		for _, b in ipairs(buttons) do
			b.Button.BackgroundColor3 = c
		end
	end)

	hookHover(row, stroke)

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

-- ------------------------------------------------------------
--  10. MultiDropdown 多选下拉
-- ------------------------------------------------------------
local function CreateMultiDropdown(tab, title, options, defaults, callback)
	assert(tab and tab.Page, "CreateMultiDropdown: 第一个参数必须是 CreateTab 返回的 tab")
	assert(type(options) == "table" and #options > 0, "CreateMultiDropdown: options 必须是非空数组")

	local row, stroke = addRow(tab, 42)
	addTitle(row, tostring(title), 150)
	makeChevron(row, COLOR.TextDim)

	local valueLabel = new("TextLabel", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -28, 0.5, 0),
		Size = UDim2.fromOffset(100, 42),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = "",
		TextSize = 12,
		TextColor3 = COLOR.Accent,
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
	corner(hit, 8)

	hookHover(row, stroke)

	local menu = new("CanvasGroup", {
		Name = "MultiMenu",
		BackgroundColor3 = Color3.fromRGB(28, 30, 36),
		BackgroundTransparency = 0.02,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		GroupTransparency = 1,
		Visible = false,
		ZIndex = 30,
		Parent = panel,
	})
	corner(menu, 8)

	local menuStroke = new("UIStroke", {
		Color = COLOR.Accent,
		Transparency = 0.5,
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, menu)

	local list = new("ScrollingFrame", {
		Name = "List",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = COLOR.Accent,
		ScrollBarImageTransparency = 0.35,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ElasticBehavior = Enum.ElasticBehavior.Never,
		ZIndex = 31,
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

	local selected = {}
	if type(defaults) == "table" then
		for _, v in ipairs(defaults) do
			for i, opt in ipairs(options) do
				if tostring(opt) == tostring(v) then
					selected[i] = true
				end
			end
		end
	elseif defaults ~= nil then
		for i, opt in ipairs(options) do
			if tostring(opt) == tostring(defaults) then
				selected[i] = true
			end
		end
	end

	local items = {}

	local function selectedList()
		local out = {}
		for i = 1, #options do
			if selected[i] then
				table.insert(out, options[i])
			end
		end
		return out
	end

	local function paintValue()
		local picked = selectedList()
		if #picked == 0 then
			valueLabel.Text = "未选择"
		elseif #picked <= 2 then
			local parts = {}
			for _, v in ipairs(picked) do
				table.insert(parts, tostring(v))
			end
			valueLabel.Text = table.concat(parts, " / ")
		else
			valueLabel.Text = tostring(#picked) .. " 项"
		end
	end

	local function paintItems()
		for i, item in ipairs(items) do
			local on = selected[i] == true
			item.Text.TextColor3 = on and COLOR.Accent or COLOR.Text
			item.Dot.BackgroundTransparency = on and 0 or 1
		end
	end

	for i, opt in ipairs(options) do
		local item = new("TextButton", {
			Name = "Item" .. i,
			Size = UDim2.new(1, 0, 0, 26),
			BackgroundColor3 = COLOR.Accent,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			LayoutOrder = i,
			ZIndex = 32,
			Parent = list,
		})
		corner(item, 6)

		local dot = new("Frame", {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromOffset(8, 13),
			Size = UDim2.fromOffset(4, 4),
			BackgroundColor3 = COLOR.Accent,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 33,
		}, item)
		corner(dot, 99)

		local txt = new("TextLabel", {
			Position = UDim2.fromOffset(18, 0),
			Size = UDim2.new(1, -24, 1, 0),
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			Text = tostring(opt),
			TextSize = 12,
			TextColor3 = COLOR.Text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 33,
		}, item)

		table.insert(items, { Button = item, Text = txt, Dot = dot })

		item.MouseEnter:Connect(function()
			tween(item, 0.12, { BackgroundTransparency = 0.86 }, Enum.EasingStyle.Quad)
		end)
		item.MouseLeave:Connect(function()
			tween(item, 0.12, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
		end)

		item.MouseButton1Click:Connect(function()
			selected[i] = not selected[i] or nil
			paintItems()
			paintValue()
			if type(callback) == "function" then
				local ok, err = pcall(callback, selectedList(), i, opt)
				if not ok then
					warn("[OrigamiUI] CreateMultiDropdown 回调出错: " .. tostring(err))
				end
			end
		end)
	end

	paintItems()
	paintValue()

	local function openMenu()
		local s = panelScale.Scale
		local itemH = 26
		local gap = 2
		local padY = 8
		local maxH = 150
		local panelH = CONFIG.PanelSize.Y.Offset

		local rawH = #options * itemH + (#options - 1) * gap + padY
		local rowAbs = row.AbsolutePosition
		local rowSize = row.AbsoluteSize
		local pAbs = panel.AbsolutePosition

		local rowTop = (rowAbs.Y - pAbs.Y) / s
		local rowBottom = rowTop + rowSize.Y / s
		local localX = (rowAbs.X - pAbs.X) / s
		local localW = rowSize.X / s

		local spaceBelow = panelH - rowBottom - 8
		local spaceAbove = rowTop - 8

		local h = math.min(rawH, maxH, math.max(spaceBelow, spaceAbove))
		h = math.max(h, math.min(rawH, 60))

		local y
		if spaceBelow >= h then
			y = rowBottom + 4
		elseif spaceAbove >= h then
			y = rowTop - h - 4
		else
			y = rowBottom + 4
		end
		y = math.clamp(y, 4, math.max(4, panelH - h - 4))

		list.ScrollBarThickness = (rawH > h) and 3 or 0
		list.CanvasPosition = Vector2.new(0, 0)

		menu.Position = UDim2.fromOffset(localX, y)
		menu.Size = UDim2.fromOffset(localW, h)
		menu.Visible = true
		menu.GroupTransparency = 1
		tween(menu, 0.18, { GroupTransparency = 0 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	end

	hit.MouseButton1Click:Connect(function()
		if currentMenu == menu then
			closeMenu()
			return
		end
		closeMenu()
		currentMenu = menu
		openMenu()
	end)

	return {
		Row = row,
		Menu = menu,
		Get = function()
			return selectedList()
		end,
		Set = function(vals)
			selected = {}
			if type(vals) == "table" then
				for _, v in ipairs(vals) do
					for i, opt in ipairs(options) do
						if tostring(opt) == tostring(v) then
							selected[i] = true
						end
					end
				end
			end
			paintItems()
			paintValue()
		end,
		Close = closeMenu,
	}
end

-- ------------------------------------------------------------
--  11. ColorPicker 颜色选择（主行 + 三条内嵌滑块）
-- ------------------------------------------------------------
local function CreateColorPicker(tab, title, defaultColor, callback)
	assert(tab and tab.Page, "CreateColorPicker: 第一个参数必须是 CreateTab 返回的 tab")

	local color = defaultColor
	if typeof(color) ~= "Color3" then
		color = Color3.fromRGB(96, 165, 250)
	end

	local mainRow, mainStroke = addRow(tab, 42)
	addTitle(mainRow, tostring(title), 130)

	local swatch = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.fromOffset(52, 22),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		ZIndex = 6,
	}, mainRow)
	corner(swatch, 6)

	new("UIStroke", {
		Color = Color3.new(1, 1, 1),
		Transparency = 0.7,
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, swatch)

	local hexLabel = new("TextLabel", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -74, 0.5, 0),
		Size = UDim2.fromOffset(84, 22),
		BackgroundTransparency = 1,
		Font = Enum.Font.Code,
		Text = "",
		TextSize = 11,
		TextColor3 = COLOR.TextDim,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 6,
	}, mainRow)

	local mainHit = new("TextButton", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 8,
	}, mainRow)
	corner(mainHit, 8)
	hookHover(mainRow, mainStroke)

	local expanded = false
	local subRows = {}

	local function paint(fire)
		swatch.BackgroundColor3 = color
		hexLabel.Text = string.format("#%02X%02X%02X",
			math.round(color.R * 255),
			math.round(color.G * 255),
			math.round(color.B * 255))
		if fire and type(callback) == "function" then
			local ok, err = pcall(callback, color)
			if not ok then
				warn("[OrigamiUI] CreateColorPicker 回调出错: " .. tostring(err))
			end
		end
	end

	paint(false)

	local rSlider = CreateSlider(tab, "  R 红", 0, 255, math.round(color.R * 255), function(v)
		color = Color3.fromRGB(math.round(v), math.round(color.G * 255), math.round(color.B * 255))
		paint(true)
	end)
	local gSlider = CreateSlider(tab, "  G 绿", 0, 255, math.round(color.G * 255), function(v)
		color = Color3.fromRGB(math.round(color.R * 255), math.round(v), math.round(color.B * 255))
		paint(true)
	end)
	local bSlider = CreateSlider(tab, "  B 蓝", 0, 255, math.round(color.B * 255), function(v)
		color = Color3.fromRGB(math.round(color.R * 255), math.round(color.G * 255), math.round(v))
		paint(true)
	end)

	subRows = { rSlider.Row, gSlider.Row, bSlider.Row }
	for _, r in ipairs(subRows) do
		r.Visible = false
	end

	local function setExpanded(v)
		expanded = v and true or false
		for _, r in ipairs(subRows) do
			r.Visible = expanded
		end
	end

	mainHit.MouseButton1Click:Connect(function()
		setExpanded(not expanded)
	end)

	return {
		Row = mainRow,
		Get = function()
			return color
		end,
		Set = function(c, fire)
			if typeof(c) ~= "Color3" then
				return
			end
			color = c
			rSlider.Set(math.round(c.R * 255), false)
			gSlider.Set(math.round(c.G * 255), false)
			bSlider.Set(math.round(c.B * 255), false)
			paint(fire == true)
		end,
		Expand = function(v)
			setExpanded(v)
		end,
		IsExpanded = function()
			return expanded
		end,
	}
end

-- ============================================================
--  v5 新增控件（第二批）：通知 / 通用对话框 / 主题 / 对外接口
-- ============================================================

-- ------------------------------------------------------------
--  12. Notify 自绘通知（不依赖 StarterGui:SetCore，绕开部分环境失败）
-- ------------------------------------------------------------
local notifyHost = new("Frame", {
	Name = "NotifyHost",
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -12, 0, 12),
	Size = UDim2.fromOffset(232, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
	BackgroundTransparency = 1,
	ZIndex = 70,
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
		Name = "Notify" .. notifySerial,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Color3.fromRGB(26, 27, 34),
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		LayoutOrder = notifySerial,
		ZIndex = 71,
		Parent = notifyHost,
	})
	corner(card, 10)

	local cardStroke = new("UIStroke", {
		Color = COLOR.Accent,
		Transparency = 0.55,
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, card)

	local cardScale = new("UIScale", { Scale = 0.92 }, card)

	new("UIListLayout", {
		Padding = UDim.new(0, 3),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, card)

	new("UIPadding", {
		PaddingTop = UDim.new(0, 10),
		PaddingBottom = UDim.new(0, 10),
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 12),
	}, card)

	local titleLbl = nil
	if opts.Title ~= false then
		titleLbl = new("TextLabel", {
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold,
			Text = tostring(opts.Title or "提示"),
			TextSize = 12,
			TextColor3 = COLOR.Accent,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			LayoutOrder = 1,
			ZIndex = 72,
		}, card)
	end

	local contentLbl = new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = tostring(opts.Content or ""),
		TextSize = 11,
		TextColor3 = COLOR.Text,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 2,
		ZIndex = 72,
	}, card)

	local alpha = Instance.new("NumberValue")
	alpha.Value = 0

	local function render()
		local a = alpha.Value
		card.BackgroundTransparency = 1 - (1 - 0.05) * a
		cardStroke.Transparency = 1 - (1 - 0.55) * a
		contentLbl.TextTransparency = 1 - a
		if titleLbl then
			titleLbl.TextTransparency = 1 - a
		end
	end
	alpha.Changed:Connect(render)
	render()

	tween(alpha, 0.22, { Value = 1 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	tween(cardScale, 0.26, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

	local dead = false
	local function dismiss()
		if dead then
			return
		end
		dead = true
		tween(alpha, 0.24, { Value = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		local tw = tween(cardScale, 0.24, { Scale = 0.94 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		tw.Completed:Once(function()
			card:Destroy()
		end)
	end

	local hit = new("TextButton", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 73,
	}, card)

	hit.MouseButton1Click:Connect(dismiss)

	task.delay(tonumber(opts.Duration) or 3, dismiss)

	return { Card = card, Dismiss = dismiss }
end

-- ------------------------------------------------------------
--  13. Dialog 通用二次确认
-- ------------------------------------------------------------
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
	Name = "DialogCard",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(300, 168),
	BackgroundColor3 = Color3.fromRGB(26, 27, 34),
	BackgroundTransparency = 0.04,
	BorderSizePixel = 0,
	ClipsDescendants = true,
	ZIndex = 81,
}, dialogHost)
corner(dialogCard, 14)

local dialogScale = new("UIScale", { Scale = 0.9 }, dialogCard)

local dialogStroke = new("UIStroke", {
	Color = COLOR.Accent,
	Transparency = 0.6,
	Thickness = 1.2,
	ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
}, dialogCard)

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
	Position = UDim2.fromOffset(16, 44),
	Size = UDim2.new(1, -32, 0, 46),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	Text = "",
	TextSize = 11,
	TextColor3 = COLOR.TextDim,
	TextWrapped = true,
	TextYAlignment = Enum.TextYAlignment.Top,
	ZIndex = 82,
}, dialogCard)

local function makeDialogBtn(text, baseColor, isRight)
	local btn = new("TextButton", {
		AnchorPoint = Vector2.new(isRight and 1 or 0, 1),
		Position = UDim2.new(isRight and 1 or 0, isRight and -14 or 14, 1, -16),
		Size = UDim2.fromOffset(126, 34),
		BackgroundColor3 = baseColor,
		BackgroundTransparency = 0.78,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = Enum.Font.GothamMedium,
		Text = text,
		TextSize = 13,
		TextColor3 = COLOR.Text,
		ZIndex = 83,
		Parent = dialogCard,
	})
	corner(btn, 9)

	local stroke = new("UIStroke", {
		Color = baseColor,
		Transparency = 0.45,
		Thickness = 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, btn)

	local scale = new("UIScale", { Scale = 1 }, btn)

	btn.MouseEnter:Connect(function()
		tween(btn, 0.15, { BackgroundTransparency = 0.55 }, Enum.EasingStyle.Quad)
		tween(stroke, 0.15, { Transparency = 0.1 }, Enum.EasingStyle.Quad)
		tween(scale, 0.15, { Scale = 1.04 }, Enum.EasingStyle.Quint)
	end)
	btn.MouseLeave:Connect(function()
		tween(btn, 0.15, { BackgroundTransparency = 0.78 }, Enum.EasingStyle.Quad)
		tween(stroke, 0.15, { Transparency = 0.45 }, Enum.EasingStyle.Quad)
		tween(scale, 0.15, { Scale = 1 }, Enum.EasingStyle.Quint)
	end)

	return btn
end

local dialogCancel = makeDialogBtn("取消", Color3.fromRGB(120, 124, 140), false)
local dialogOk = makeDialogBtn("确定", COLOR.Accent, true)

local dialogAlpha = Instance.new("NumberValue")
dialogAlpha.Value = 0

local function dialogRender()
	local a = dialogAlpha.Value
	dialogCard.BackgroundTransparency = 1 - (1 - 0.04) * a
	dialogStroke.Transparency = 1 - (1 - 0.6) * a
	dialogTitle.TextTransparency = 1 - a
	dialogDesc.TextTransparency = 1 - a
	dialogOk.TextTransparency = 1 - a
	dialogCancel.TextTransparency = 1 - a
	dialogOk.BackgroundTransparency = 1 - (1 - 0.78) * a
	dialogCancel.BackgroundTransparency = 1 - (1 - 0.78) * a
end
dialogAlpha.Changed:Connect(dialogRender)
dialogRender()

local dialogOpen = false
local dialogOnOk = nil
local dialogOnCancel = nil

local function hideDialog(runCallback)
	if not dialogOpen then
		return
	end
	dialogOpen = false

	tween(dialogAlpha, 0.18, { Value = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	tween(dialogScale, 0.18, { Scale = 0.92 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	tween(dialogOverlay, 0.18, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

	task.delay(0.19, function()
		if dialogOpen then
			return
		end
		dialogHost.Visible = false
		if runCallback then
			local fn = runCallback
			task.spawn(function()
				local ok, err = pcall(fn)
				if not ok then
					warn("[OrigamiUI] Dialog 回调出错: " .. tostring(err))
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
	dialogOnOk = opts.OnConfirm
	dialogOnCancel = opts.OnCancel

	dialogOpen = true
	dialogHost.Visible = true
	dialogAlpha.Value = 0
	dialogScale.Scale = 0.9
	dialogOverlay.BackgroundTransparency = 1
	dialogRender()

	tween(dialogAlpha, 0.22, { Value = 1 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	tween(dialogScale, 0.3, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	tween(dialogOverlay, 0.22, { BackgroundTransparency = 0.45 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
end

dialogOk.MouseButton1Click:Connect(function()
	local fn = dialogOnOk
	hideDialog(fn)
end)
dialogCancel.MouseButton1Click:Connect(function()
	local fn = dialogOnCancel
	hideDialog(fn)
end)
dialogOverlay.MouseButton1Click:Connect(function()
	local fn = dialogOnCancel
	hideDialog(fn)
end)

-- ------------------------------------------------------------
--  14. 主题 / 窗口级接口
-- ------------------------------------------------------------
local function SetAccent(color)
	if typeof(color) ~= "Color3" then
		return false
	end

	COLOR.Accent = color

	local seq = ColorSequence.new({
		ColorSequenceKeypoint.new(0.00, color),
		ColorSequenceKeypoint.new(0.50, COLOR.Accent2),
		ColorSequenceKeypoint.new(1.00, color),
	})

	pcall(function()
		panelRingGrad.Color = seq
	end)
	pcall(function()
		tintGrad.Color = seq
	end)
	pcall(function()
		ringGrad.Color = seq
	end)

	for _, tab in ipairs(tabs) do
		pcall(function()
			tab.Indicator.BackgroundColor3 = color
			tab.Button.BackgroundColor3 = color
		end)
	end

	for _, fn in ipairs(accentHooks) do
		pcall(fn, color)
	end

	return true
end

local function SetTheme(theme)
	if type(theme) ~= "table" then
		return false
	end
	for k, v in pairs(theme) do
		if typeof(v) == "Color3" and COLOR[k] ~= nil then
			COLOR[k] = v
		end
	end
	pcall(function()
		panel.BackgroundColor3 = COLOR.Panel
		dim.BackgroundColor3 = Color3.new(0, 0, 0)
		titleLabel.TextColor3 = COLOR.Text
	end)
	SetAccent(COLOR.Accent)
	return true
end

local subtitleLabel = nil
for _, child in ipairs(titleBar:GetChildren()) do
	if child:IsA("TextLabel") and child.Text == CONFIG.Subtitle then
		subtitleLabel = child
	end
end

local function SetSubtitle(text)
	if subtitleLabel then
		subtitleLabel.Text = tostring(text or "")
	end
end

local function SetPanelSize(w, h)
	local width = math.max(280, tonumber(w) or CONFIG.PanelSize.X.Offset)
	local height = math.max(200, tonumber(h) or CONFIG.PanelSize.Y.Offset)

	CONFIG.PanelSize = UDim2.fromOffset(width, height)
	panel.Size = CONFIG.PanelSize

	local vpSize = workspace.CurrentCamera.ViewportSize
	BASE_SCALE = math.clamp(math.min(
		1,
		(vpSize.X - 40) / width,
		(vpSize.Y - 40) / height
	), 0.45, 1)

	panelScale.Scale = BASE_SCALE
	return CONFIG.PanelSize
end

local function SetScale(v)
	local s = tonumber(v)
	if not s then
		s = BASE_SCALE
	end
	panelScale.Scale = math.clamp(s, 0.2, 2)
end

local function SetPanelTransparency(t)
	local a = math.clamp(tonumber(t) or 0.06, 0, 1)
	panel.BackgroundTransparency = a
end

local function SetImage(kind, url)
	local target = tostring(kind or "panel")
	local u = tostring(url or "")

	if target == "panel" or target == "both" then
		if IMAGES.Targets.panel then
			IMAGES.Targets.panel.Image = u
		end
		IMAGES.Applied.panel = u
	end

	if target == "mini" or target == "both" then
		if IMAGES.Targets.mini then
			IMAGES.Targets.mini.Image = u
		end
		IMAGES.Applied.mini = u
	end

	return true
end

local function ImageState()
	return {
		Panel = IMAGES.Applied.panel,
		Mini = IMAGES.Applied.mini,
		RepoAsset = IMAGES.Downloaded,
		RepoError = IMAGES.DownloadErr,
		PanelStyle = IMAGES.PanelStyle,
		MiniStyle = IMAGES.MiniStyle,
	}
end

local function ReloadImages()
	task.spawn(function()
		local ok, err = pcall(reloadImages)
		if not ok then
			warn("[OrigamiUI] 重新加载图片失败: " .. tostring(err))
		end
	end)
end

-- ------------------------------------------------------------
--  15. 对外接口表
-- ------------------------------------------------------------
local OrigamiUI = {}

OrigamiUI.Version = "v5"
OrigamiUI.Build = "origami-lite-v5"

-- 窗口
OrigamiUI.Open = openPanel
OrigamiUI.Close = closeAll
OrigamiUI.Minimize = toMini
OrigamiUI.Restore = fromMini
OrigamiUI.Toggle = function()
	if state == "open" then
		toMini()
	elseif state == "mini" then
		fromMini()
	else
		openPanel()
	end
end
OrigamiUI.IsOpen = function()
	return state == "open", state
end
OrigamiUI.GetState = function()
	return state
end
OrigamiUI.Destroy = function()
	pcall(function()
		gui:Destroy()
	end)
end

-- 文本
OrigamiUI.SetTitle = function(t)
	titleLabel.Text = tostring(t)
end

-- 原控件
OrigamiUI.CreateTab = CreateTab
OrigamiUI.CreateButton = CreateButton
OrigamiUI.CreateToggle = CreateToggle
OrigamiUI.CreateDropdown = CreateDropdown
OrigamiUI.CreateInput = CreateInput
OrigamiUI.CreateParagraph = CreateParagraph

-- v5 新增控件
OrigamiUI.CreateSlider = CreateSlider
OrigamiUI.CreateKeybind = CreateKeybind
OrigamiUI.CreateDivider = CreateDivider
OrigamiUI.CreateLabel = CreateLabel
OrigamiUI.CreateImage = CreateImage
OrigamiUI.CreateTextArea = CreateTextArea
OrigamiUI.CreateSpacer = CreateSpacer
OrigamiUI.CreateProgress = CreateProgress
OrigamiUI.CreateSegment = CreateSegment
OrigamiUI.CreateMultiDropdown = CreateMultiDropdown
OrigamiUI.CreateColorPicker = CreateColorPicker

-- v5 新增窗体级能力
OrigamiUI.Notify = Notify
OrigamiUI.Dialog = Dialog
OrigamiUI.SetAccent = SetAccent
OrigamiUI.SetTheme = SetTheme
OrigamiUI.SetSubtitle = SetSubtitle
OrigamiUI.SetPanelSize = SetPanelSize
OrigamiUI.SetScale = SetScale
OrigamiUI.SetTransparency = SetPanelTransparency
OrigamiUI.SetImage = SetImage
OrigamiUI.ImageState = ImageState
OrigamiUI.ReloadImages = ReloadImages
OrigamiUI.DownloadRepoImage = function()
	return downloadRepoImage()
end

-- 事件钩子
OrigamiUI.OnOpen = function(fn)
	HOOKS.open = fn
end
OrigamiUI.OnClose = function(fn)
	HOOKS.close = fn
end
OrigamiUI.OnMinimize = function(fn)
	HOOKS.mini = fn
end
OrigamiUI.OnRestore = function(fn)
	HOOKS.restore = fn
end

-- 工具
OrigamiUI.SelectTab = selectTab
OrigamiUI.CloseMenu = closeMenu
OrigamiUI.GetTabs = function()
	return tabs
end
OrigamiUI.GetColors = function()
	return COLOR
end

-- 原始引用
OrigamiUI.Gui = gui
OrigamiUI.Panel = panel
OrigamiUI.TabBar = tabBar
OrigamiUI.Content = contentHost
OrigamiUI.Config = CONFIG
OrigamiUI.Colors = COLOR
OrigamiUI.Images = IMAGES

-- ============================================================
--  WindUI 兼容层（老脚本直接抄写法也能跑）
-- ============================================================
local WindUI = {}

function WindUI:Notify(args)
	args = args or {}
	Notify({
		Title = args.Title or "通知",
		Content = args.Content or args.Text or "",
		Duration = args.Duration or 3,
	})
	pcall(function()
		game:GetService("StarterGui"):SetCore("SendNotification", {
			Title = args.Title or "通知",
			Text = args.Content or "",
			Duration = args.Duration or 3,
		})
	end)
end

function WindUI:Dialog(args)
	args = args or {}
	Dialog({
		Title = args.Title,
		Content = args.Content,
		ConfirmText = args.Button1 or args.ConfirmText,
		CancelText = args.Button2 or args.CancelText,
		OnConfirm = args.Callback or args.OnConfirm,
		OnCancel = args.OnCancel,
	})
end

function WindUI:CreateWindow(args)
	args = args or {}
	if args.Title then
		OrigamiUI.SetTitle(args.Title)
	end

	local windowMock = {}

	function windowMock:Tab(tabArgs)
		tabArgs = tabArgs or {}
		local realTab = OrigamiUI.CreateTab(tabArgs.Title or "标签")
		local tabMock = {}

		tabMock.Button = function(self, btnArgs)
			btnArgs = btnArgs or {}
			return OrigamiUI.CreateButton(realTab, btnArgs.Title, btnArgs.Callback)
		end

		tabMock.Toggle = function(self, tArgs)
			tArgs = tArgs or {}
			local defaultVal = tArgs.Default
			if defaultVal == nil then
				defaultVal = tArgs.CurrentValue
			end
			return OrigamiUI.CreateToggle(realTab, tArgs.Title, defaultVal, tArgs.Callback)
		end

		tabMock.Slider = function(self, sArgs)
			sArgs = sArgs or {}
			return OrigamiUI.CreateSlider(
				realTab,
				sArgs.Title,
				sArgs.Min or 0,
				sArgs.Max or 100,
				sArgs.Value or sArgs.Default or 50,
				sArgs.Callback,
				sArgs.Suffix,
				sArgs.Step
			)
		end

		tabMock.Dropdown = function(self, dArgs)
			dArgs = dArgs or {}
			local options = dArgs.Values or dArgs.Options or {}
			local defaultOpt = dArgs.Value
			if defaultOpt == nil then
				defaultOpt = dArgs.CurrentOption
			end
			if defaultOpt == nil then
				defaultOpt = options[1]
			end

			if dArgs.Multi == true or dArgs.MultiSelect == true then
				local multi = OrigamiUI.CreateMultiDropdown(
					realTab,
					dArgs.Title,
					options,
					defaultOpt,
					dArgs.Callback
				)
				return {
					SetOptions = function() end,
					SetValue = function(self, val)
						multi.Set(val)
					end,
					GetValue = function()
						return multi.Get()
					end,
					Refresh = function() end,
					Select = function(self, val)
						multi.Set(val)
					end,
				}
			end

			local dd = OrigamiUI.CreateDropdown(realTab, dArgs.Title, options, defaultOpt, dArgs.Callback)
			return {
				SetOptions = function() end,
				SetValue = function(self, val)
					dd.Set(val)
				end,
				GetValue = function()
					return dd.Get()
				end,
				Refresh = function() end,
				Select = function(self, val)
					dd.Set(val)
				end,
			}
		end

		tabMock.Input = function(self, iArgs)
			iArgs = iArgs or {}
			local value = iArgs.Value
			if value == nil then
				value = iArgs.CurrentValue
			end
			if iArgs.MultiLine == true then
				return OrigamiUI.CreateTextArea(realTab, iArgs.Title, value, iArgs.Callback)
			end
			return OrigamiUI.CreateInput(realTab, iArgs.Title, value, iArgs.Callback)
		end

		tabMock.Keybind = function(self, kArgs)
			kArgs = kArgs or {}
			return OrigamiUI.CreateKeybind(realTab, kArgs.Title, kArgs.Value or kArgs.Default, kArgs.Callback)
		end

		tabMock.Colorpicker = function(self, cArgs)
			cArgs = cArgs or {}
			return OrigamiUI.CreateColorPicker(realTab, cArgs.Title, cArgs.Default or cArgs.Value, cArgs.Callback)
		end

		tabMock.Paragraph = function(self, pArgs)
			pArgs = pArgs or {}
			local p = OrigamiUI.CreateParagraph(realTab, pArgs.Title, pArgs.Desc or pArgs.Content)
			return {
				SetTitle = function(self, t)
					if p.SetTitle then
						p.SetTitle(t)
					end
				end,
				SetDesc = function(self, d)
					if p.SetDesc then
						p.SetDesc(d)
					end
				end,
				SetColor = function() end,
			}
		end

		tabMock.Section = function(self, sArgs)
			sArgs = sArgs or {}
			OrigamiUI.CreateDivider(realTab, sArgs.Title or sArgs.Text)
		end

		tabMock.Divider = tabMock.Section

		tabMock.Label = function(self, lArgs)
			lArgs = lArgs or {}
			return OrigamiUI.CreateLabel(realTab, lArgs.Title or lArgs.Text, lArgs.Desc)
		end

		tabMock.Image = function(self, imArgs)
			imArgs = imArgs or {}
			return OrigamiUI.CreateImage(realTab, imArgs.Image or imArgs.Url, imArgs.Height, imArgs.Caption)
		end

		tabMock.Progress = function(self, prArgs)
			prArgs = prArgs or {}
			return OrigamiUI.CreateProgress(realTab, prArgs.Title, prArgs.Value or 0, prArgs.Text)
		end

		tabMock.Segment = function(self, sgArgs)
			sgArgs = sgArgs or {}
			return OrigamiUI.CreateSegment(
				realTab,
				sgArgs.Title,
				sgArgs.Options or sgArgs.Values or {},
				sgArgs.Default,
				sgArgs.Callback
			)
		end

		return tabMock
	end

	windowMock.Dialog = function(self, args)
		return OrigamiUI.Dialog(args)
	end

	windowMock.Notify = function(self, args)
		return WindUI:Notify(args)
	end

	windowMock.SetTitle = function(self, t)
		OrigamiUI.SetTitle(t)
	end

	windowMock.Destroy = function()
		OrigamiUI.Destroy()
	end

	windowMock.SelectTab = function(self, t)
		if type(t) == "string" then
			for _, tab in ipairs(tabs) do
				if tab.Title == t then
					selectTab(tab)
					return
				end
			end
		elseif type(t) == "table" and t.Page then
			selectTab(t)
		end
	end

	return windowMock
end

-- 一键生成演示页：不调用就不会有任何额外控件，方便上机验证全部新接口
local function BuildDemo()
	local t1 = OrigamiUI.CreateTab("主页")
	OrigamiUI.CreateParagraph(t1, "OrigamiUI v5",
		"面板背景走仓库图，小方块走 Roblox 资源图；仓库读不到会自动回退到 rbxassetid。")
	OrigamiUI.CreateButton(t1, "点我弹通知", function()
		Notify({ Title = "OrigamiUI", Content = "按钮回调正常", Duration = 2 })
	end)
	OrigamiUI.CreateToggle(t1, "示例开关", true, function(v)
		Notify({ Title = "开关", Content = v and "已开启" or "已关闭", Duration = 1.5 })
	end)
	OrigamiUI.CreateSlider(t1, "示例滑条", 0, 100, 40, function() end, "%")
	OrigamiUI.CreateButton(t1, "二次确认对话框", function()
		Dialog({
			Title = "确认执行？",
			Content = "这里是通用对话框，可自定义标题、正文、按钮文字与回调。",
			ConfirmText = "执行",
			OnConfirm = function()
				Notify({ Title = "已执行", Content = "OnConfirm 回调触发" })
			end,
		})
	end)

	local t2 = OrigamiUI.CreateTab("控件")
	OrigamiUI.CreateDivider(t2, "输入类")
	OrigamiUI.CreateInput(t2, "文本", "", function() end)
	OrigamiUI.CreateTextArea(t2, "多行文本", "")
	OrigamiUI.CreateDropdown(t2, "下拉单选", { "甲", "乙", "丙" }, "甲", function() end)
	OrigamiUI.CreateMultiDropdown(t2, "下拉多选", { "一", "二", "三" }, { "一" }, function() end)
	OrigamiUI.CreateSegment(t2, "分段选择", { "低", "中", "高" }, "中", function() end)
	OrigamiUI.CreateDivider(t2, "数值与外观")
	OrigamiUI.CreateProgress(t2, "进度条", 35)
	OrigamiUI.CreateColorPicker(t2, "颜色", Color3.fromRGB(96, 165, 250), function() end)
	OrigamiUI.CreateKeybind(t2, "按键绑定", Enum.KeyCode.RightControl, function() end)

	local t3 = OrigamiUI.CreateTab("关于")
	OrigamiUI.CreateLabel(t3, "v5 接口",
		"CreateTab / Button / Toggle / Slider / Keybind / Dropdown / MultiDropdown / "
		.. "Input / TextArea / Segment / Progress / ColorPicker / Divider / Label / "
		.. "Image / Spacer / Paragraph / Notify / Dialog / SetAccent / SetPanelSize ...")
	OrigamiUI.CreateImage(t3, CONFIG.BgImage, 90, "当前面板图")
	OrigamiUI.CreateButton(t3, "重新加载图片", function()
		OrigamiUI.ReloadImages()
	end)

	return true
end

OrigamiUI.BuildDemo = BuildDemo

OrigamiUI.WindUI = WindUI
OrigamiUI.Window = WindUI:CreateWindow()

_G.OrigamiUI = OrigamiUI

return OrigamiUI
