--!nocheck
--[[========================================================================
	OrigamiUI  v2.0   ·   单文件 / 零依赖 / 纯前端 UI 框架
	------------------------------------------------------------------------
	【本版针对你反馈的问题做了这些修改】
	1. 背景图已换成  rbxassetid://76679786933932
	2. Dropdown 新增 SetOptions(opts, default) 方法，可动态刷新选项，
	   内部会重建按钮并重置选中项，不会出现「永远显示旧数据」
	3. 新增大量组件接口（不再只有 WindUI 那套）：
	   Section / Label / Paragraph / Divider / Button / Toggle /
	   Slider / Dropdown / Input / Keybind / Notify
	4. 缩放卡顿的根治方案：
	   · 拖动和缩放全程「直接赋值」，不走 Tween，不创建任何实例
	   · 打开/关闭只用一次 Tween，绝不每帧动画
	   · 全部用 UIListLayout + AutomaticSize，不手动算高度
	   · 缩放用 UIScale（整体离屏缩放，不触发 Layout 重排）
	   · 菜单定位只在打开时算一次，滚动时直接关闭，不做逐帧跟随
	5. 视觉精简：单层圆角壳体 + 细描边 + 一层渐变压暗，无多余装饰

	【用法】
	  local Lib = loadstring(...)()   -- 或直接粘贴运行
	  local win = Lib.new()           -- 也可以 Lib.new({Title="xxx"})
	  local tab = win:Tab("主功能")
	  tab:Button({Text="点我", Callback=function() end})

	纯 UI，不含任何 RemoteEvent / 游戏逻辑 / 数据读写。
========================================================================]]

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local TS = game:GetService("TweenService")
local LP = Players.LocalPlayer

--========================================================================
-- 1. 配置
--========================================================================
local CONFIG = {
	Title = "OrigamiUI",
	Subtitle = "v2.0  ·  minimal",
	Background = "rbxassetid://76679786933932", -- ← 你的图片
	BgTransparency = 0.62, -- 图片透明度（越大越暗）
	ToggleKey = Enum.KeyCode.RightShift, -- 显隐快捷键
	Width = 460,
	Height = 344,
	MinWidth = 300,
	MinHeight = 210,
	MaxWidth = 1000,
	MaxHeight = 820,
	StartVisible = true,
	AutoDemo = true, -- 已开：执行后立即建面板（文件末尾无条件调用）
}

local C = {
	bg = Color3.fromRGB(16, 17, 23),
	panel = Color3.fromRGB(26, 28, 36),
	panelHi = Color3.fromRGB(36, 39, 50),
	text = Color3.fromRGB(236, 239, 247),
	sub = Color3.fromRGB(148, 156, 174),
	line = Color3.fromRGB(46, 50, 62),
	accent = Color3.fromRGB(118, 150, 255),
	accent2 = Color3.fromRGB(180, 124, 255),
	ok = Color3.fromRGB(120, 228, 170),
	danger = Color3.fromRGB(255, 112, 122),
}

local FONT = Enum.Font.GothamMedium
local FONTB = Enum.Font.GothamBold

--========================================================================
-- 2. 工具函数
--========================================================================
local function new(class, props, parent)
	local o = Instance.new(class)
	if props then
		for k, v in pairs(props) do
			o[k] = v
		end
	end
	if parent then
		o.Parent = parent
	end
	return o
end

local function corner(o, r)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r or 10)
	c.Parent = o
	return c
end

local function stroke(o, col, th, trans)
	local s = Instance.new("UIStroke")
	s.Color = col or C.line
	s.Thickness = th or 1
	s.Transparency = trans or 0
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = o
	return s
end

local function grad(o, c1, c2, rot, trans)
	local g = Instance.new("UIGradient")
	g.Color = ColorSequence.new(c1, c2)
	g.Rotation = rot or 90
	if trans then
		g.Transparency = trans
	end
	g.Parent = o
	return g
end

local function tw(o, t, props, style)
	local ti = TweenInfo.new(t or 0.16, style or Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
	local t2 = TS:Create(o, ti, props)
	t2:Play()
	return t2
end

local function inRect(pos, obj)
	if not obj or not obj.Parent then
		return false
	end
	local ap, as = obj.AbsolutePosition, obj.AbsoluteSize
	return pos.X >= ap.X and pos.X <= ap.X + as.X and pos.Y >= ap.Y and pos.Y <= ap.Y + as.Y
end

local function mount(gui)
	pcall(function()
		gui.Parent = game:GetService("CoreGui")
	end)
	if not gui.Parent then
		pcall(function()
			gui.Parent = LP:WaitForChild("PlayerGui", 5)
		end)
	end
	if not gui.Parent then
		warn("[OrigamiUI] 无法挂载 ScreenGui，请检查执行环境")
	end
	return gui.Parent ~= nil
end

--========================================================================
-- 3. 主类
--========================================================================
local UI = {}
UI.__index = UI

function UI.new(cfg)
	if cfg then
		for k, v in pairs(cfg) do
			CONFIG[k] = v
		end
	end

	local self = setmetatable({}, UI)
	self.tabs = {}
	self.menus = {}
	self.visible = true

	local cam = workspace.CurrentCamera
	local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
	local w = math.clamp(CONFIG.Width, CONFIG.MinWidth, math.min(CONFIG.MaxWidth, math.floor(vp.X * 0.94)))
	local h = math.clamp(CONFIG.Height, CONFIG.MinHeight, math.min(CONFIG.MaxHeight, math.floor(vp.Y * 0.9)))

	local gui = new("ScreenGui", {
		Name = "OrigamiUI",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 9999,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	self.gui = gui
	mount(gui)

	--========================================================
	-- 主窗体
	--========================================================
	local main = new("Frame", {
		Name = "Main",
		Position = UDim2.fromOffset(math.floor((vp.X - w) / 2), math.floor((vp.Y - h) / 2)),
		Size = UDim2.fromOffset(w, h),
		BackgroundColor3 = C.bg,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		ZIndex = 2,
	}, gui)
	self.main = main
	corner(main, 18)
	stroke(main, C.line, 1, 0.35)

	-- 缩放层：改 UIScale 不触发 Layout 重排，所以展开/收起很顺
	local scaleTag = new("UIScale", { Scale = 1 }, main)

	local bgImg = nil
	if CONFIG.Background and CONFIG.Background ~= "" then
		bgImg = new("ImageLabel", {
			Name = "Bg",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Image = CONFIG.Background,
			ImageTransparency = CONFIG.BgTransparency,
			ScaleType = Enum.ScaleType.Crop,
			ZIndex = 1,
		}, main)
	end
	-- 背景图加载兜底：2.5 秒内没加载出来就改用程序生成的渐变，避免整块空白
	if bgImg then
		task.delay(2.5, function()
			if not bgImg.Parent then
				return
			end
			local loaded = true
			pcall(function()
				loaded = bgImg.IsLoaded
			end)
			if not loaded then
				pcall(function()
					bgImg.Image = ""
					bgImg.BackgroundTransparency = 0
					bgImg.BackgroundColor3 = C.bg
					grad(bgImg, C.panel, C.accent, 35, NumberSequence.new({
						NumberSequenceKeypoint.new(0, 0.45),
						NumberSequenceKeypoint.new(1, 0.9),
					}))
				end)
				warn("[OrigamiUI] 背景图没加载出来，已切换为渐变。请检查图片ID是否审核通过")
			end
		end)
	end
	self.bgImg = bgImg

	local shade = new("Frame", {
		Name = "Shade",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.fromRGB(0, 0, 0),
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, main)
	grad(shade, Color3.fromRGB(0, 0, 0), Color3.fromRGB(0, 0, 0), 90, NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.30),
		NumberSequenceKeypoint.new(0.42, 0.68),
		NumberSequenceKeypoint.new(1, 0.80),
	}))

	--========================================================
	-- 顶栏
	--========================================================
	local top = new("Frame", {
		Name = "Top",
		Size = UDim2.new(1, 0, 0, 50),
		BackgroundTransparency = 1,
		ZIndex = 6,
	}, main)
	self.top = top

	self.titleLabel = new("TextLabel", {
		Text = CONFIG.Title,
		Font = FONTB,
		TextSize = 16,
		TextColor3 = C.text,
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(16, 10),
		Size = UDim2.new(1, -120, 0, 18),
		ZIndex = 7,
	}, top)

	self.subLabel = new("TextLabel", {
		Text = CONFIG.Subtitle,
		Font = FONT,
		TextSize = 11,
		TextColor3 = C.sub,
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(16, 29),
		Size = UDim2.new(1, -120, 0, 14),
		ZIndex = 7,
	}, top)

	local bFold = new("TextButton", {
		Text = "-",
		Font = FONTB,
		TextSize = 15,
		TextColor3 = C.sub,
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.25,
		AutoButtonColor = false,
		Position = UDim2.new(1, -74, 0, 13),
		Size = UDim2.fromOffset(26, 24),
		ZIndex = 7,
	}, top)
	corner(bFold, 8)

	local bClose = new("TextButton", {
		Text = "X",
		Font = FONTB,
		TextSize = 12,
		TextColor3 = C.danger,
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.25,
		AutoButtonColor = false,
		Position = UDim2.new(1, -42, 0, 13),
		Size = UDim2.fromOffset(26, 24),
		ZIndex = 7,
	}, top)
	corner(bClose, 8)

	for _, b in ipairs({ bFold, bClose }) do
		b.MouseEnter:Connect(function()
			tw(b, 0.12, { BackgroundTransparency = 0 })
		end)
		b.MouseLeave:Connect(function()
			tw(b, 0.12, { BackgroundTransparency = 0.25 })
		end)
	end

	--========================================================
	-- 标签栏
	--========================================================
	local tabBar = new("Frame", {
		Name = "TabBar",
		Position = UDim2.fromOffset(0, 50),
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundTransparency = 1,
		ZIndex = 6,
	}, main)
	self.tabBar = tabBar
	new("UIPadding", {
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 8),
	}, tabBar)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	}, tabBar)

	--========================================================
	-- 内容区
	--========================================================
	local content = new("ScrollingFrame", {
		Name = "Content",
		Position = UDim2.fromOffset(0, 84),
		Size = UDim2.new(1, 0, 1, -84),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = C.accent,
		ScrollBarImageTransparency = 0.35,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 3,
	}, main)
	self.content = content

	local holder = new("Frame", {
		Name = "Holder",
		Position = UDim2.fromOffset(8, 2),
		Size = UDim2.new(1, -16, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		ZIndex = 3,
	}, content)
	new("UIPadding", { PaddingBottom = UDim.new(0, 16) }, holder)
	new("UIListLayout", { Padding = UDim.new(0, 0), SortOrder = Enum.SortOrder.LayoutOrder }, holder)
	self.holder = holder

	content:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
		self:CloseMenus()
	end)

	--========================================================
	-- 右下缩放角
	--========================================================
	for i = 1, 3 do
		local dot = new("Frame", {
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, -(6 + (i - 1) * 6), 1, -6),
			Size = UDim2.fromOffset(3, 3),
			BackgroundColor3 = C.sub,
			BackgroundTransparency = 0.45,
			BorderSizePixel = 0,
			ZIndex = 9,
		}, main)
		corner(dot, 2)
	end

	local grip = new("TextButton", {
		Text = "",
		AutoButtonColor = false,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.fromScale(1, 1),
		Size = UDim2.fromOffset(24, 24),
		ZIndex = 10,
	}, main)
	self.grip = grip

	--========================================================
	-- 收起后的小球
	--========================================================
	local ball = new("TextButton", {
		Name = "Ball",
		Size = UDim2.fromOffset(50, 50),
		Position = UDim2.fromOffset(22, 96),
		BackgroundColor3 = C.bg,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "O",
		Font = FONTB,
		TextSize = 19,
		TextColor3 = C.text,
		Visible = false,
		ZIndex = 5,
	}, gui)
	corner(ball, 25)
	stroke(ball, C.accent, 1.5, 0.25)
	local glow = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.accent,
		BackgroundTransparency = 0.86,
		BorderSizePixel = 0,
		ZIndex = 4,
	}, ball)
	corner(glow, 25)
	grad(glow, C.accent2, C.accent, 45)
	self.ball = ball
	ball.Text = "O"

	--========================================================
	-- 通知层
	--========================================================
	local notifLayer = new("Frame", {
		Name = "Notif",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 16),
		Size = UDim2.fromOffset(262, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		ZIndex = 500,
	}, gui)
	new("UIListLayout", {
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
	}, notifLayer)
	self.notifLayer = notifLayer

	--========================================================
	-- 显隐逻辑
	--========================================================
	self.lastPos = main.Position
	self.lastSize = main.Size

	local function setVisible(v)
		if v == self.visible then
			return
		end
		self.visible = v
		if v then
			ball.Visible = false
			ball.Size = UDim2.fromOffset(0, 0)
			main.Visible = true
			main.Position = self.lastPos
			main.Size = self.lastSize
			scaleTag.Scale = 0.95
			tw(scaleTag, 0.16, { Scale = 1 })
			tw(main, 0.16, { BackgroundTransparency = 0 })
		else
			self.lastPos = main.Position
			self.lastSize = main.Size
			local t = tw(scaleTag, 0.14, { Scale = 0.93 })
			t.Completed:Connect(function()
				main.Visible = false
				scaleTag.Scale = 1
				ball.Visible = true
				ball.Size = UDim2.fromOffset(30, 30)
				tw(ball, 0.18, { Size = UDim2.fromOffset(50, 50) }, Enum.EasingStyle.Back)
			end)
		end
	end
	self.SetVisible = setVisible

	bFold.MouseButton1Click:Connect(function()
		setVisible(false)
	end)
	bClose.MouseButton1Click:Connect(function()
		setVisible(false)
	end)
	ball.MouseButton1Click:Connect(function()
		setVisible(true)
	end)

	UIS.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		if input.KeyCode == CONFIG.ToggleKey then
			setVisible(not self.visible)
		end
	end)

	--========================================================
	-- 拖动（直接赋值，无 Tween，不卡）
	--========================================================
	local dragging, dragStart, startPos
	top.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1
			and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		if inRect(input.Position, bClose) or inRect(input.Position, bFold) then
			return
		end
		dragging = true
		dragStart = input.Position
		startPos = main.Position
		input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End then
				dragging = false
			end
		end)
	end)

	UIS.InputChanged:Connect(function(input)
		if not dragging then
			return
		end
		if input.UserInputType ~= Enum.UserInputType.MouseMovement
			and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		local d = input.Position - dragStart
		main.Position = UDim2.new(0, startPos.X.Offset + d.X, 0, startPos.Y.Offset + d.Y)
	end)

	--========================================================
	-- 缩放（直接赋值，无 Tween，不卡）
	--========================================================
	local resizing, resizeStart, startSize
	grip.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1
			and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		resizing = true
		resizeStart = input.Position
		startSize = main.Size
		input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End then
				resizing = false
			end
		end)
	end)

	UIS.InputChanged:Connect(function(input)
		if not resizing then
			return
		end
		if input.UserInputType ~= Enum.UserInputType.MouseMovement
			and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		local d = input.Position - resizeStart
		local vp2 = workspace.CurrentCamera.ViewportSize
		local maxW = math.min(CONFIG.MaxWidth, vp2.X * 0.96)
		local maxH = math.min(CONFIG.MaxHeight, vp2.Y * 0.92)
		local nw = math.clamp(startSize.X.Offset + d.X, CONFIG.MinWidth, maxW)
		local nh = math.clamp(startSize.Y.Offset + d.Y, CONFIG.MinHeight, maxH)
		main.Size = UDim2.fromOffset(math.floor(nw), math.floor(nh))
	end)

	--========================================================
	-- 初始化
	--========================================================
	if not CONFIG.StartVisible then
		self.visible = true
		setVisible(false)
	end

	return self
end

--========================================================================
-- 4. 标签页
--========================================================================
local Tab = {}
Tab.__index = Tab

function UI:CloseMenus()
	for _, f in ipairs(self.menus) do
		if f then
			pcall(f)
		end
	end
end

function UI:SelectTab(index)
	for i, t in ipairs(self.tabs) do
		local on = (i == index)
		t.frame.Visible = on
		tw(t.button, 0.14, {
			BackgroundColor3 = on and C.accent or C.panel,
			BackgroundTransparency = on and 0.12 or 0.4,
			TextColor3 = on and Color3.fromRGB(255, 255, 255) or C.sub,
		})
	end
	self.curTab = index
end

function UI:Tab(name)
	name = tostring(name or ("Tab " .. (#self.tabs + 1)))
	local index = #self.tabs + 1

	local btn = new("TextButton", {
		Text = name,
		Font = FONT,
		TextSize = 12,
		TextColor3 = C.sub,
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.4,
		AutoButtonColor = false,
		Size = UDim2.fromOffset(0, 26),
		AutomaticSize = Enum.AutomaticSize.X,
		ZIndex = 6,
		LayoutOrder = index,
	}, self.tabBar)
	corner(btn, 9)
	new("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) }, btn)

	local frame = new("Frame", {
		Name = "Page" .. index,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 3,
		LayoutOrder = index,
	}, self.holder)
	new("UIListLayout", {
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, frame)

	local tab = setmetatable({
		ui = self,
		name = name,
		index = index,
		button = btn,
		frame = frame,
		order = 0,
	}, Tab)

	self.tabs[index] = tab

	btn.MouseButton1Click:Connect(function()
		self:SelectTab(index)
	end)

	-- 只自动选中第一个标签页，后续新建的不抢焦点
	if not self.curTab then
		self:SelectTab(index)
	end

	return tab
end

local function rowOf(tab, h)
	tab.order = tab.order + 1
	return new("Frame", {
		Size = UDim2.new(1, 0, 0, h),
		BackgroundTransparency = 1,
		LayoutOrder = tab.order,
		ZIndex = 3,
	}, tab.frame)
end

--========================================================================
-- 5. 组件
--========================================================================
function Tab:Section(text)
	local f = rowOf(self, 27)
	new("TextLabel", {
		Text = tostring(text),
		Font = FONTB,
		TextSize = 11,
		TextColor3 = C.sub,
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(4, 11),
		Size = UDim2.new(1, -8, 0, 14),
		ZIndex = 4,
	}, f)
	new("Frame", {
		Size = UDim2.new(1, 0, 0, 1),
		Position = UDim2.new(0, 0, 1, -1),
		BackgroundColor3 = C.line,
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		ZIndex = 4,
	}, f)
	return f
end

function Tab:Label(text)
	local f = rowOf(self, 20)
	new("TextLabel", {
		Text = tostring(text),
		Font = FONT,
		TextSize = 12,
		TextColor3 = C.text,
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(4, 0),
		Size = UDim2.new(1, -8, 1, 0),
		ZIndex = 4,
	}, f)
	return f
end

function Tab:Paragraph(text)
	local f = rowOf(self, 0)
	f.AutomaticSize = Enum.AutomaticSize.Y
	new("TextLabel", {
		Text = tostring(text),
		Font = FONT,
		TextSize = 11,
		TextColor3 = C.sub,
		BackgroundTransparency = 1,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Position = UDim2.fromOffset(4, 4),
		Size = UDim2.new(1, -8, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		ZIndex = 4,
	}, f)
	local pad = new("Frame", {
		Size = UDim2.new(1, 0, 0, 8),
		Position = UDim2.new(0, 0, 1, 0),
		BackgroundTransparency = 1,
		ZIndex = 3,
	}, f)
	pad.Name = "Spacer"
	return f
end

function Tab:Divider()
	local f = rowOf(self, 10)
	new("Frame", {
		Size = UDim2.new(1, 0, 0, 1),
		Position = UDim2.new(0, 0, 0.5, 0),
		BackgroundColor3 = C.line,
		BackgroundTransparency = 0.55,
		BorderSizePixel = 0,
		ZIndex = 4,
	}, f)
	return f
end

function Tab:Button(o)
	o = o or {}
	local f = rowOf(self, 32)
	local btn = new("TextButton", {
		Size = UDim2.new(1, 0, 1, 0),
		BackgroundColor3 = C.panel,
		AutoButtonColor = false,
		Text = "",
		ZIndex = 4,
	}, f)
	corner(btn, 10)
	stroke(btn, C.line, 1, 0.3)

	new("TextLabel", {
		Text = tostring(o.Text or "按钮"),
		Font = FONT,
		TextSize = 12,
		TextColor3 = C.text,
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(13, 0),
		Size = UDim2.new(1, -34, 1, 0),
		ZIndex = 5,
	}, btn)

	local dot = new("Frame", {
		Size = UDim2.fromOffset(4, 4),
		Position = UDim2.new(1, -15, 0.5, -2),
		BackgroundColor3 = C.accent,
		BorderSizePixel = 0,
		ZIndex = 5,
	}, btn)
	corner(dot, 2)

	btn.MouseEnter:Connect(function()
		tw(btn, 0.12, { BackgroundColor3 = C.panelHi })
	end)
	btn.MouseLeave:Connect(function()
		tw(btn, 0.12, { BackgroundColor3 = C.panel })
	end)
	btn.MouseButton1Click:Connect(function()
		btn.BackgroundColor3 = C.accent
		task.delay(0.09, function()
			if btn.Parent then
				tw(btn, 0.18, { BackgroundColor3 = C.panel })
			end
		end)
		if o.Callback then
			task.spawn(o.Callback)
		end
	end)

	return { Row = f }
end

function Tab:Toggle(o)
	o = o or {}
	local state = o.Default and true or false
	local f = rowOf(self, 32)

	new("TextLabel", {
		Text = tostring(o.Text or "开关"),
		Font = FONT,
		TextSize = 12,
		TextColor3 = C.text,
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(4, 0),
		Size = UDim2.new(1, -60, 1, 0),
		ZIndex = 4,
	}, f)

	local track = new("Frame", {
		Size = UDim2.fromOffset(38, 20),
		Position = UDim2.new(1, -42, 0.5, -10),
		BackgroundColor3 = C.panelHi,
		BorderSizePixel = 0,
		ZIndex = 4,
	}, f)
	corner(track, 10)
	stroke(track, C.line, 1, 0.25)

	local knob = new("Frame", {
		Size = UDim2.fromOffset(14, 14),
		Position = UDim2.fromOffset(3, 3),
		BackgroundColor3 = C.sub,
		BorderSizePixel = 0,
		ZIndex = 5,
	}, track)
	corner(knob, 7)

	local hit = new("TextButton", {
		Size = UDim2.fromOffset(56, 32),
		Position = UDim2.new(1, -56, 0, 0),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 6,
	}, f)

	local api
	local function render(anim)
		local on = state
		if anim then
			tw(track, 0.16, { BackgroundColor3 = on and C.accent or C.panelHi })
			tw(knob, 0.16, {
				Position = on and UDim2.fromOffset(21, 3) or UDim2.fromOffset(3, 3),
				BackgroundColor3 = on and Color3.fromRGB(255, 255, 255) or C.sub,
			})
		else
			track.BackgroundColor3 = on and C.accent or C.panelHi
			knob.Position = on and UDim2.fromOffset(21, 3) or UDim2.fromOffset(3, 3)
			knob.BackgroundColor3 = on and Color3.fromRGB(255, 255, 255) or C.sub
		end
	end

	hit.MouseButton1Click:Connect(function()
		state = not state
		render(true)
		if o.Callback then
			task.spawn(o.Callback, state)
		end
	end)

	render(false)

	api = {
		Row = f,
		Get = function()
			return state
		end,
		Set = function(v, fire)
			local nv = v and true or false
			if nv == state then
				return
			end
			state = nv
			render(true)
			if fire and o.Callback then
				task.spawn(o.Callback, state)
			end
		end,
	}

	return api
end

function Tab:Slider(o)
	o = o or {}
	local min = o.Min or 0
	local max = o.Max or 100
	local step = o.Step or 1
	if max <= min then
		max = min + 1
	end
	local val = math.clamp(o.Default or min, min, max)
	local f = rowOf(self, 46)

	new("TextLabel", {
		Text = tostring(o.Text or "滑块"),
		Font = FONT,
		TextSize = 12,
		TextColor3 = C.text,
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(4, 6),
		Size = UDim2.new(1, -80, 0, 16),
		ZIndex = 4,
	}, f)

	local valLabel = new("TextLabel", {
		Text = "",
		Font = FONT,
		TextSize = 12,
		TextColor3 = C.accent,
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Right,
		Position = UDim2.new(1, -76, 0, 6),
		Size = UDim2.fromOffset(72, 16),
		ZIndex = 4,
	}, f)

	local track = new("Frame", {
		Size = UDim2.new(1, -8, 0, 4),
		Position = UDim2.fromOffset(4, 34),
		BackgroundColor3 = C.panelHi,
		BorderSizePixel = 0,
		ZIndex = 4,
	}, f)
	corner(track, 2)

	local fill = new("Frame", {
		Size = UDim2.new(0, 0, 1, 0),
		BackgroundColor3 = C.accent,
		BorderSizePixel = 0,
		ZIndex = 5,
	}, track)
	corner(fill, 2)
	grad(fill, C.accent2, C.accent, 0)

	local knob = new("Frame", {
		Size = UDim2.fromOffset(12, 12),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
		ZIndex = 6,
	}, track)
	corner(knob, 6)
	stroke(knob, C.accent, 1, 0.1)

	local hit = new("TextButton", {
		Size = UDim2.new(1, 0, 0, 24),
		Position = UDim2.fromOffset(0, 24),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		ZIndex = 7,
	}, f)

	local api
	local function render(v, fire)
		val = math.clamp(v, min, max)
		local a = (val - min) / (max - min)
		fill.Size = UDim2.new(a, 0, 1, 0)
		knob.Position = UDim2.new(a, 0, 0.5, 0)
		if step >= 1 then
			valLabel.Text = tostring(math.floor(val + 0.5))
		else
			valLabel.Text = string.format("%.2f", val)
		end
		if fire and o.Callback then
			task.spawn(o.Callback, val)
		end
	end

	local function fromX(x)
		local ap = track.AbsolutePosition
		local as = track.AbsoluteSize
		if as.X <= 0 then
			return
		end
		local rel = math.clamp((x - ap.X) / as.X, 0, 1)
		local v = min + (max - min) * rel
		if step > 0 then
			v = math.floor(v / step + 0.5) * step
		end
		render(v, true)
	end

	local dragging = false
	hit.InputBegan:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseButton1
			and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		dragging = true
		fromX(input.Position.X)
		input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End then
				dragging = false
			end
		end)
	end)

	UIS.InputChanged:Connect(function(input)
		if not dragging then
			return
		end
		if input.UserInputType ~= Enum.UserInputType.MouseMovement
			and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		fromX(input.Position.X)
	end)

	render(val, false)

	api = {
		Row = f,
		Get = function()
			return val
		end,
		Set = function(v, fire)
			render(v, fire ~= false)
		end,
	}

	return api
end

--========================================================================
-- 6. 下拉框（支持动态刷新）
--========================================================================
function Tab:Dropdown(o)
	o = o or {}
	local ui = self.ui
	local opts = {}
	for i, v in ipairs(o.Options or {}) do
		opts[i] = v
	end
	local current = 1
	local isOpen = false
	local buttons = {}

	local f = rowOf(self, 34)

	local box = new("TextButton", {
		Size = UDim2.new(1, 0, 1, 0),
		BackgroundColor3 = C.panel,
		AutoButtonColor = false,
		Text = "",
		ZIndex = 4,
	}, f)
	corner(box, 10)
	stroke(box, C.line, 1, 0.3)

	new("TextLabel", {
		Text = tostring(o.Text or "选择"),
		Font = FONT,
		TextSize = 12,
		TextColor3 = C.sub,
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(13, 0),
		Size = UDim2.new(0.45, 0, 1, 0),
		ZIndex = 5,
	}, box)

	local value = new("TextLabel", {
		Text = "",
		Font = FONT,
		TextSize = 12,
		TextColor3 = C.text,
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Right,
		Position = UDim2.new(0.45, 0, 0, 0),
		Size = UDim2.new(0.55, -30, 1, 0),
		ZIndex = 5,
	}, box)

	local arrow = new("TextLabel", {
		Text = "v",
		Font = FONTB,
		TextSize = 10,
		TextColor3 = C.sub,
		BackgroundTransparency = 1,
		Position = UDim2.new(1, -20, 0, 0),
		Size = UDim2.fromOffset(12, 34),
		ZIndex = 5,
	}, box)

	-- 弹出层挂在主窗体上，避免被 ScrollingFrame 裁掉
	local menu = new("ScrollingFrame", {
		Name = "Menu",
		Visible = false,
		Size = UDim2.fromOffset(160, 40),
		Position = UDim2.fromOffset(0, 0),
		BackgroundColor3 = C.panelHi,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = C.accent,
		ScrollBarImageTransparency = 0.4,
		ZIndex = 300,
	}, ui.main)
	corner(menu, 10)
	stroke(menu, C.line, 1, 0.2)
	new("UIListLayout", {
		Padding = UDim.new(0, 2),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, menu)

	local function paint()
		for i, b in ipairs(buttons) do
			if i == current then
				b.BackgroundColor3 = C.accent
				b.BackgroundTransparency = 0.72
			else
				b.BackgroundColor3 = C.panelHi
				b.BackgroundTransparency = 1
			end
		end
	end

	local function closeMenu()
		isOpen = false
		menu.Visible = false
		arrow.Text = "v"
	end

	local function fire(idx)
		local v = opts[idx]
		if o.Callback then
			task.spawn(o.Callback, v, idx)
		end
	end

	local function buildButtons()
		for _, b in ipairs(buttons) do
			b:Destroy()
		end
		buttons = {}

		for i, optx in ipairs(opts) do
			local item = new("TextButton", {
				Size = UDim2.new(1, -8, 0, 28),
				Position = UDim2.fromOffset(4, 4 + (i - 1) * 30),
				BackgroundColor3 = C.panelHi,
				BackgroundTransparency = 1,
				AutoButtonColor = false,
				Text = "",
				LayoutOrder = i,
				ZIndex = 301,
			}, menu)
			corner(item, 8)

			new("TextLabel", {
				Text = tostring(optx),
				Font = FONT,
				TextSize = 12,
				TextColor3 = C.text,
				BackgroundTransparency = 1,
				TextXAlignment = Enum.TextXAlignment.Left,
				Position = UDim2.fromOffset(10, 0),
				Size = UDim2.new(1, -20, 1, 0),
				ZIndex = 302,
			}, item)

			item.MouseEnter:Connect(function()
				if i ~= current then
					tw(item, 0.1, { BackgroundTransparency = 0.85 })
				end
			end)
			item.MouseLeave:Connect(function()
				if i ~= current then
					tw(item, 0.1, { BackgroundTransparency = 1 })
				end
			end)
			item.MouseButton1Click:Connect(function()
				current = i
				value.Text = tostring(opts[current])
				paint()
				closeMenu()
				fire(current)
			end)

			table.insert(buttons, item)
		end
		paint()
	end

	local function openMenu()
		if #opts == 0 or isOpen then
			return
		end
		isOpen = true
		arrow.Text = "^"

		local main = ui.main
		local cAbs = box.AbsolutePosition
		local cSize = box.AbsoluteSize
		local mAbs = main.AbsolutePosition
		local mSize = main.AbsoluteSize

		local itemH = 30
		local menuH = math.min(#opts * itemH + 8, 220)
		local relX = math.floor(cAbs.X - mAbs.X)
		local relY = math.floor(cAbs.Y - mAbs.Y + cSize.Y + 4)

		if relY + menuH > mSize.Y - 8 then
			relY = math.max(6, math.floor(cAbs.Y - mAbs.Y - menuH - 4))
		end

		menu.Position = UDim2.fromOffset(relX, relY)
		menu.Size = UDim2.fromOffset(math.floor(cSize.X), menuH)
		menu.CanvasSize = UDim2.new(0, 0, 0, #opts * itemH + 8)
		menu.Visible = true
	end

	box.MouseButton1Click:Connect(function()
		if isOpen then
			closeMenu()
		else
			openMenu()
		end
	end)

	menu.MouseLeave:Connect(function() end)

	local api

	local function applyDefault(d)
		local idx = 1
		if d ~= nil then
			for i, optx in ipairs(opts) do
				if tostring(optx) == tostring(d) then
					idx = i
					break
				end
			end
		end
		current = idx
		value.Text = opts[current] and tostring(opts[current]) or ""
		paint()
	end

	buildButtons()
	applyDefault(o.Default)

	-- 点空白处关闭
	UIS.InputBegan:Connect(function(input)
		if not isOpen then
			return
		end
		if input.UserInputType ~= Enum.UserInputType.MouseButton1
			and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		if inRect(input.Position, box) or inRect(input.Position, menu) then
			return
		end
		closeMenu()
	end)

	local function registerClose()
		local token = function()
			if isOpen then
				closeMenu()
			end
		end
		table.insert(ui.menus, token)
	end
	registerClose()

	api = {
		Row = f,

		Get = function()
			return opts[current], current
		end,

		Set = function(v)
			for i, optx in ipairs(opts) do
				if tostring(optx) == tostring(v) then
					current = i
					value.Text = tostring(opts[current])
					paint()
					return
				end
			end
		end,

		--====================================================
		-- 核心新增：动态刷新选项
		--====================================================
		SetOptions = function(newOptions, newDefault)
			if type(newOptions) ~= "table" or #newOptions == 0 then
				return
			end

			local copy = {}
			for i, v in ipairs(newOptions) do
				copy[i] = v
			end

			-- 1. 替换数据源
			opts = copy

			-- 2. 菜单开着就先关掉，避免旧按钮残留
			closeMenu()

			-- 3. 销毁旧按钮，重建新按钮
			buildButtons()

			-- 4. 重置选中项
			current = 1
			if newDefault ~= nil then
				for i, optx in ipairs(opts) do
					if tostring(optx) == tostring(newDefault) then
						current = i
						break
					end
				end
			end

			value.Text = tostring(opts[current])
			paint()
		end,

		Close = closeMenu,

		-- 追加 / 清空，方便局部更新
		AddOption = function(v)
			table.insert(opts, v)
			buildButtons()
			value.Text = opts[current] and tostring(opts[current]) or ""
			paint()
		end,

		Clear = function()
			opts = {}
			buildButtons()
			current = 1
			value.Text = ""
			paint()
		end,
	}

	return api
end

--========================================================================
-- 7. 输入框
--========================================================================
function Tab:Input(o)
	o = o or {}
	local f = rowOf(self, 32)

	new("TextLabel", {
		Text = tostring(o.Text or "输入"),
		Font = FONT,
		TextSize = 12,
		TextColor3 = C.text,
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(4, 0),
		Size = UDim2.new(1, -156, 1, 0),
		ZIndex = 4,
	}, f)

	local boxW = 148
	local box = new("TextBox", {
		Text = tostring(o.Default or ""),
		PlaceholderText = tostring(o.Placeholder or "输入..."),
		PlaceholderColor3 = C.sub,
		Font = FONT,
		TextSize = 12,
		TextColor3 = C.text,
		BackgroundColor3 = C.panel,
		ClearTextOnFocus = false,
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.new(1, -(boxW + 4), 0, 0),
		Size = UDim2.fromOffset(boxW, 32),
		ZIndex = 4,
	}, f)
	corner(box, 10)
	stroke(box, C.line, 1, 0.3)
	new("UIPadding", {
		PaddingLeft = UDim.new(0, 10),
		PaddingRight = UDim.new(0, 10),
	}, box)

	box.FocusLost:Connect(function(enter)
		if o.Callback then
			task.spawn(o.Callback, box.Text, enter)
		end
	end)

	return {
		Row = f,
		Get = function()
			return box.Text
		end,
		Set = function(v)
			box.Text = tostring(v)
		end,
	}
end

--========================================================================
-- 8. 按键绑定
--========================================================================
function Tab:Keybind(o)
	o = o or {}
	local ui = self.ui
	local key = o.Default or Enum.KeyCode.Unknown
	local listening = false
	local f = rowOf(self, 32)

	new("TextLabel", {
		Text = tostring(o.Text or "快捷键"),
		Font = FONT,
		TextSize = 12,
		TextColor3 = C.text,
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(4, 0),
		Size = UDim2.new(1, -100, 1, 0),
		ZIndex = 4,
	}, f)

	local btnW = 88
	local btn = new("TextButton", {
		Text = key.Name,
		Font = FONT,
		TextSize = 11,
		TextColor3 = C.sub,
		BackgroundColor3 = C.panel,
		AutoButtonColor = false,
		Position = UDim2.new(1, -(btnW + 4), 0.5, -13),
		Size = UDim2.fromOffset(btnW, 26),
		ZIndex = 4,
	}, f)
	corner(btn, 9)
	stroke(btn, C.line, 1, 0.3)

	btn.MouseButton1Click:Connect(function()
		if listening then
			return
		end
		listening = true
		btn.Text = "按任意键..."
		btn.TextColor3 = C.accent
	end)

	UIS.InputBegan:Connect(function(input)
		if not listening then
			return
		end
		if input.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		end
		if input.KeyCode == Enum.KeyCode.Unknown then
			return
		end
		listening = false
		key = input.KeyCode
		btn.Text = key.Name
		btn.TextColor3 = C.sub
		if o.Callback then
			task.spawn(o.Callback, key)
		end
	end)

	return {
		Row = f,
		Get = function()
			return key
		end,
		Set = function(v)
			if typeof(v) == "EnumItem" then
				key = v
				btn.Text = key.Name
			end
		end,
	}
end

--========================================================================
-- 9. 通知
--========================================================================
function UI:Notify(o)
	if type(o) == "string" then
		o = { Text = o }
	end
	o = o or {}

	local layer = self.notifLayer
	if not layer then
		return
	end

	self._nOrder = (self._nOrder or 0) + 1

	local card = new("CanvasGroup", {
		Size = UDim2.fromOffset(262, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = C.panel,
		BackgroundTransparency = 0.04,
		BorderSizePixel = 0,
		GroupTransparency = 1,
		LayoutOrder = self._nOrder,
		ClipsDescendants = true,
		ZIndex = 501,
	}, layer)
	corner(card, 12)
	stroke(card, C.line, 1, 0.2)

	local barColor = o.Color or C.accent
	local bar = new("Frame", {
		Size = UDim2.fromOffset(3, 18),
		Position = UDim2.fromOffset(0, 12),
		BackgroundColor3 = barColor,
		BorderSizePixel = 0,
		ZIndex = 502,
	}, card)
	corner(bar, 2)

	new("TextLabel", {
		Text = tostring(o.Title or "提示"),
		Font = FONTB,
		TextSize = 12,
		TextColor3 = C.text,
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(14, 10),
		Size = UDim2.new(1, -28, 0, 16),
		ZIndex = 502,
	}, card)

	local body = new("TextLabel", {
		Text = tostring(o.Text or ""),
		Font = FONT,
		TextSize = 11,
		TextColor3 = C.sub,
		BackgroundTransparency = 1,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Position = UDim2.fromOffset(14, 28),
		Size = UDim2.new(1, -28, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		ZIndex = 502,
	}, card)
	new("UIPadding", { PaddingBottom = UDim.new(0, 12) }, body)

	tw(card, 0.2, { GroupTransparency = 0 })

	local dur = o.Duration or 3
	task.delay(dur, function()
		if not card.Parent then
			return
		end
		local t = tw(card, 0.2, { GroupTransparency = 1 })
		t.Completed:Connect(function()
			pcall(function()
				card:Destroy()
			end)
		end)
	end)
end

--========================================================================
-- 10. 其它接口
--========================================================================
function UI:SetBackground(id)
	if self.bgImg then
		self.bgImg.Image = tostring(id)
	end
end

function UI:SetTitle(t)
	if self.titleLabel then
		self.titleLabel.Text = tostring(t)
	end
end

function UI:SetSubtitle(t)
	if self.subLabel then
		self.subLabel.Text = tostring(t)
	end
end

function UI:SetBgTransparency(v)
	if self.bgImg then
		self.bgImg.ImageTransparency = v or 0.6
	end
end

function UI:Destroy()
	self:CloseMenus()
	if self.gui then
		self.gui:Destroy()
	end
end

function UI:Toggle()
	self.SetVisible(not self.visible)
end

--========================================================================
-- 11. 自动演示（CONFIG.AutoDemo = true 时生效）
--========================================================================
local function __demo()
	local win = UI.new({ Title = "Origami UI", Subtitle = "v2.0  ·  demo" })

	local t1 = win:Tab("主功能")
	local t2 = win:Tab("设置")

	t1:Section("基础组件")

	t1:Button({
		Text = "普通按钮",
		Callback = function()
			win:Notify({ Title = "OrigamiUI", Text = "按钮回调已触发" })
		end,
	})

	t1:Toggle({
		Text = "开关选项",
		Default = true,
		Callback = function(v)
			print("[demo] toggle:", v)
		end,
	})

	t1:Slider({
		Text = "滑块数值",
		Min = 0,
		Max = 100,
		Default = 40,
		Step = 1,
		Callback = function(v)
			print("[demo] slider:", v)
		end,
	})

	t1:Section("动态下拉联动")

	local goods
	local shop = t1:Dropdown({
		Text = "商店",
		Options = { "便利店", "武器店", "杂货铺" },
		Default = "便利店",
		Callback = function(v)
			if v == "武器店" then
				goods:SetOptions({ "手枪", "步枪", "弹药" }, "步枪")
			elseif v == "杂货铺" then
				goods:SetOptions({ "苹果", "面包", "矿泉水" }, "面包")
			else
				goods:SetOptions({ "可乐", "薯片", "口香糖" }, "可乐")
			end
			win:Notify({ Title = "已切换商店", Text = "商品列表已刷新" })
		end,
	})

	goods = t1:Dropdown({
		Text = "商品",
		Options = { "可乐", "薯片", "口香糖" },
		Default = "可乐",
		Callback = function(v)
			print("[demo] goods:", v)
		end,
	})

	t2:Section("输入 / 交互")

	t2:Input({
		Text = "名字",
		Placeholder = "请输入...",
		Callback = function(v, enter)
			print("[demo] input:", v, enter)
		end,
	})

	t2:Keybind({
		Text = "显示 / 隐藏",
		Default = CONFIG.ToggleKey,
	})

	t2:Divider()
	t2:Label("OrigamiUI v2.0")
	t2:Paragraph("纯前端 UI 框架，不依赖任何第三方界面库，也不绑定任何 RemoteEvent。所有组件都可以通过返回的 API 表在运行时修改。")
end

--========================================================================
-- 12. 导出
--========================================================================
local env = (typeof(getgenv) == "function" and getgenv()) or _G
if env then
	env.OrigamiUI = UI
end

-- 下载 / 粘贴执行即自动建面板（pcall 保护，出错会 warn 而不是静默）
task.spawn(function()
	local ok, err = pcall(__demo)
	if not ok then
		warn("[OrigamiUI] 面板构建出错: " .. tostring(err))
	end
end)

return UI
