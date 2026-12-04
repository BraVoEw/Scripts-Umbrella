local qLocalization = (function()
	local lib = {}

	local a = function(...)
		return ...
	end

	local state = {
		lang = Menu.Find("SettingsHidden", "", "", "", "Main", "Language"),
		instances = {},
	}

	local setters = {
		ToolTip = "tooltip",
	}

	local helpers
	do
		helpers = {
			resolve = a(function(root, path)
				for key in path:gmatch("[^.]+") do
					if type(root) ~= "table" then
						return
					end

					root = root[key]
				end

				return root
			end),

			is_object = a(function(value)
				return type(value) == "table" or type(value) == "userdata"
			end),

			has_method = a(function(object, name)
				return helpers.is_object(object) and type(object[name]) == "function"
			end),

			is_menu_object = a(function(value)
				return helpers.has_method(value, "Name") and helpers.has_method(value, "Type")
			end),

			is_list = a(function(value)
				if type(value) ~= "table" or #value == 0 then
					return false
				end

				for i = 1, #value do
					if type(value[i]) ~= "string" then
						return false
					end
				end

				return true
			end),

			is_indexed_list = a(function(object)
				return helpers.has_method(object, "List") and not helpers.has_method(object, "ListEnabled")
			end),
		}
	end

	function lib.new(translations)
		local languages = {}

		for i, name in ipairs(state.lang and state.lang:List() or {}) do
			local code = name:match("%a+")

			if code and translations[code] then
				languages[i - 1] = code
			end
		end

		local localization = {
			translations = translations,
			languages = languages,
			objects = {},
		}

		local methods
		do
			methods = {
				get_language = a(function(language_index)
					if language_index == nil and state.lang then
						language_index = state.lang:Get()
					end

					return localization.languages[language_index] or "en"
				end),

				localize = a(function(path, language_index)
					if type(path) ~= "string" then
						return path
					end

					local language = methods.get_language(language_index)

					return helpers.resolve(localization.translations[language], path)
						or helpers.resolve(localization.translations.en, path)
						or path
				end),

				has = a(function(path)
					if type(path) ~= "string" then
						return false
					end

					return helpers.resolve(localization.translations.en, path) ~= nil
						or helpers.resolve(localization.translations[methods.get_language()], path) ~= nil
				end),

				localize_items = a(function(items, language_index)
					local result, localized = {}, false

					for i = 1, #items do
						local value = items[i]

						if methods.has(value) then
							result[i] = methods.localize(value, language_index)
							localized = true
						else
							result[i] = value
						end
					end

					return result, localized
				end),

				apply = a(function(object, kind, path, language_index)
					if kind == "label" then
						object:ForceLocalization(methods.localize(path, language_index))
					elseif kind == "tooltip" then
						object:ToolTip(methods.localize(path, language_index))
					elseif kind == "items" then
						local value = object:Get()

						object:Update((methods.localize_items(path, language_index)))
						object:Set(value)
					end
				end),

				track = a(function(object, kind, path, apply_now)
					local record = localization.objects[object]

					if record == nil then
						record = {}
						localization.objects[object] = record
					end

					record[kind] = path

					if apply_now then
						methods.apply(object, kind, path)
					end
				end),

				register = a(function(object, path)
					if not methods.has(path) or not helpers.has_method(object, "ForceLocalization") then
						return
					end

					methods.track(object, "label", path, true)
				end),

				update = a(function(language_index)
					for object, record in pairs(localization.objects) do
						for kind, path in pairs(record) do
							methods.apply(object, kind, path, language_index)
						end
					end
				end),

				wrap = a(function(target, bind_self)
					if not helpers.is_object(target) then
						return target
					end

					local proxy

					proxy = setmetatable({}, {
						__index = function(_, key)
							local member = target[key]

							if type(member) ~= "function" then
								return member
							end

							return function(...)
								local args = table.pack(...)

								if bind_self and args[1] == proxy then
									table.remove(args, 1)
									args.n = args.n - 1
								end

								if key == "Switch" and args.n < 2 then
									args[2] = false
									args.n = 2
								end

								local name_path, item_paths

								if setters[key] then
									if methods.has(args[1]) then
										methods.track(target, setters[key], args[1], false)

										args[1] = methods.localize(args[1])
									end
								else
									local name_index = bind_self and 1 or args.n

									if methods.has(args[name_index]) then
										name_path = args[name_index]
									end

									local items_index

									if key == "Combo" then
										items_index = 2
									elseif key == "Update" and helpers.is_indexed_list(target) then
										items_index = 1
									end

									if items_index ~= nil and helpers.is_list(args[items_index]) then
										local items, localized = methods.localize_items(args[items_index])

										if localized then
											item_paths = args[items_index]
											args[items_index] = items
										end
									end
								end

								local results

								if bind_self then
									results = table.pack(member(target, table.unpack(args, 1, args.n)))
								else
									results = table.pack(member(table.unpack(args, 1, args.n)))
								end

								for i = 1, results.n do
									local result = results[i]

									if helpers.is_menu_object(result) then
										if name_path then
											methods.register(result, name_path)
										end

										if item_paths then
											methods.track(result, "items", item_paths, false)
											item_paths = nil
										end

										results[i] = methods.wrap(result, true)
									end
								end

								if item_paths then
									methods.track(target, "items", item_paths, false)
								end

								return table.unpack(results, 1, results.n)
							end
						end,

						__newindex = function(_, key, value)
							target[key] = value
						end,
					})

					return proxy
				end),
			}
		end

		state.instances[methods] = true

		return {
			GetLanguage = methods.get_language,

			Get = methods.localize,
			Localize = methods.localize,

			Update = methods.update,
			Register = methods.register,

			Wrap = methods.wrap,

			WrapLibrary = function(library)
				return methods.wrap(library, false)
			end,
		}
	end

	if state.lang then
		state.lang:SetCallback(function(this)
			local language_index = this:Get()

			for methods in pairs(state.instances) do
				methods.update(language_index)
			end
		end, true)
	else
		Log.Write("[qLocalization] Language widget not found, using English fallback")
	end

	return lib
end)()

local localization = qLocalization.new({
	en = {
		pf_group_main = "Main",
		pf_group_look = "Display",
		pf_enable = "Enable",
		pf_enable_tip = "Find a party among players\nwho have this script",
		pf_gear_extra = "Extra",
		pf_scale = "Window size",
		pf_debug = "Debug log",
		pf_debug_tip = "Writes what the script is doing\nto the log",
		pf_key = "Open window",
		pf_key_tip = "Opens and closes the window\nin the main menu",
		pf_open = "Open window",
		pf_tg_btn = "Our Telegram channel",
		pf_note = "New party alerts",
		pf_note_tip = "Shows a card in the main menu\nwhen someone creates a party",
		pf_gear_note = "Alerts",
		pf_note_sound = "Sound",
		pf_note_fit = "Only parties for my rank",
		pf_bind_name = "Party Finder",
		pf_nav_find = "Find a party",
		pf_nav_mine = "My party",
		pf_nav_profile = "Profile",
		pf_open_n = "Open parties: %d",
		pf_tg = "Our Telegram",
		pf_create = "Create party",
		pf_f_rank = "My rank",
		pf_f_role = "Needs my role",
		pf_f_full = "Hide full",
		pf_f_all = "All",
		pf_mode_0 = "All Pick",
		pf_mode_1 = "Ranked",
		pf_mode_2 = "Turbo",
		pf_mode_3 = "Single Draft",
		pf_mode_4 = "Midway of Madness",
		pf_coop = "co-op for four",
		pf_coop_roles = "Roles do not matter in this mode",
		pf_join = "Join",
		pf_open_mine = "Open",
		pf_rank_no = "not your rank",
		pf_full = "full",
		pf_yours = "yours",
		pf_they = "looking for %s",
		pf_we = "you need %s",
		pf_any = "any role",
		pf_empty = "No open parties right now",
		pf_empty_hint = "Create your own, players with the script will see it",
		pf_empty_f = "Nothing fits the filters",
		pf_loading = "Loading parties",
		pf_wait = "Waiting for an invite from %s",
		pf_in = "Invite accepted, you are in the party",
		pf_declined = "The host declined",
		pf_gone = "The party is gone",
		pf_err_full = "The party is full",
		pf_err_rank = "Your rank does not fit this party",
		pf_err_busy = "You are already waiting to join a party",
		pf_err_mine = "Close your own party first",
		pf_err_net = "No connection to the party server",
		pf_closed_full = "The party is full, it is off the list",
		pf_closed_leave = "You left the party, it is off the list",
		pf_closed_find = "You started a search, the party is off the list",
		pf_joined_chat = "Party Finder: %s is joining your party",
		pf_joined_log = "%s is joining",
		pf_form = "New party",
		pf_form_sub = "Players join by themselves, the script sends them an invite",
		pf_f_mode = "Mode",
		pf_f_roles = "Who you need",
		pf_anyone = "Anyone",
		pf_f_spread = "Who can join by rank",
		pf_spread_0 = "Close",
		pf_spread_1 = "Wider",
		pf_spread_2 = "Anyone",
		pf_range_all = "Lets everyone in",
		pf_range_one = "Lets in: %s only",
		pf_range = "Lets in: %s to %s",
		pf_f_lang = "Language",
		pf_f_size = "Already in your party",
		pf_mine_left = "%d min left",
		pf_slots = "%d of %d",
		pf_extend = "+10 min",
		pf_close = "Close party",
		pf_mine_hint = "Your party is on the list. Players join by themselves, you do not need to do anything.",
		pf_mine_log = "Who is joining",
		pf_mine_none = "Nobody yet",
		pf_wait_title = "Joining a party",
		pf_wait_hint = "The host's script sends the invite, yours accepts it. Usually takes a few seconds.",
		pf_p_rank = "Rank",
		pf_p_rank_tip = "Taken from your Dota profile",
		pf_p_roles = "Roles I play",
		pf_p_roles_tip = "Used by the role filter and sent with your request",
		pf_p_lang = "Party language",
		pf_p_data = "The script sends your Steam ID, nickname, rank and roles to the party server. Nothing else.",
		pf_p_off = "Turn off search",
		pf_c_title = "Find a teammate",
		pf_c_text = "When on, the script sends your Steam ID, nickname, rank and roles to our party server. Players with Party Finder see your party and join it in one click.",
		pf_c_on = "Turn on",
		pf_norank = "Uncalibrated",
		pf_medal_1 = "Herald",
		pf_medal_2 = "Guardian",
		pf_medal_3 = "Crusader",
		pf_medal_4 = "Archon",
		pf_medal_5 = "Legend",
		pf_medal_6 = "Ancient",
		pf_medal_7 = "Divine",
		pf_medal_8 = "Immortal",
		pf_role_1 = "Carry",
		pf_role_2 = "Mid",
		pf_role_3 = "Offlane",
		pf_role_4 = "Support 4",
		pf_role_5 = "Support 5",
		pf_rolel_1 = "carry",
		pf_rolel_2 = "mid",
		pf_rolel_3 = "offlane",
		pf_rolel_4 = "support 4",
		pf_rolel_5 = "support 5",
		pf_n_title = "New party",
		pf_n_now = "just now",
		pf_link = "Opening in your browser",
		pf_online = "Online: %d",
		pf_notice = "Notice",
		pf_err_banned = "Party search is closed for you",
		pf_err_paused = "Party search is paused, check back later",
		pf_accent = "Window color",
		pf_group_party = "My party",
		pf_auto_extend = "Keep my party open",
		pf_auto_extend_tip = "Adds 10 minutes by itself\nwhile you are in the main menu",
		pf_join_sound = "Sound when someone joins",
		pf_join_chat = "Chat line when someone joins",
		pf_note_time = "Shown for",
		pf_sec = "%d s",
		pf_note_side = "Screen side",
		pf_side_right = "Right",
		pf_side_left = "Left",
		pf_note_snd = "Alert sound",
		pf_snd_1 = "Ding",
		pf_snd_2 = "Team message",
		pf_snd_3 = "Tip",
		pf_snd_4 = "Popup",
		pf_snd_5 = "Item ready",
		pf_snd_6 = "Ready check",
	},
	ru = {
		pf_group_main = "Основное",
		pf_group_look = "Отображение",
		pf_enable = "Включить",
		pf_enable_tip = "Поиск пати среди игроков,\nу которых есть этот скрипт",
		pf_gear_extra = "Дополнительно",
		pf_scale = "Размер окна",
		pf_debug = "Отладка в лог",
		pf_debug_tip = "Пишет в лог, что сейчас делает скрипт",
		pf_key = "Открыть окно",
		pf_key_tip = "Открывает и закрывает окно\nв главном меню",
		pf_open = "Открыть окно",
		pf_tg_btn = "Наш Telegram канал",
		pf_note = "Уведомления о новых пати",
		pf_note_tip = "Показывает карточку в главном меню,\nкогда кто-то создал пати",
		pf_gear_note = "Уведомления",
		pf_note_sound = "Звук",
		pf_note_fit = "Только пати под мой ранг",
		pf_bind_name = "Party Finder",
		pf_nav_find = "Найти пати",
		pf_nav_mine = "Моя пати",
		pf_nav_profile = "Профиль",
		pf_open_n = "Открытых пати: %d",
		pf_tg = "Наш Telegram",
		pf_create = "Создать пати",
		pf_f_rank = "Мой ранг",
		pf_f_role = "Нужна моя роль",
		pf_f_full = "Скрыть полные",
		pf_f_all = "Все",
		pf_mode_0 = "All Pick",
		pf_mode_1 = "Рейтинг",
		pf_mode_2 = "Турбо",
		pf_mode_3 = "Сингл драфт",
		pf_mode_4 = "Балаган безумия",
		pf_coop = "кооператив на четверых",
		pf_coop_roles = "В этом режиме роли не важны",
		pf_join = "Зайти",
		pf_open_mine = "Открыть",
		pf_rank_no = "не твой ранг",
		pf_full = "полная",
		pf_yours = "твоя",
		pf_they = "ищут %s",
		pf_we = "ищешь %s",
		pf_any = "любые роли",
		pf_empty = "Сейчас открытых пати нет",
		pf_empty_hint = "Создай свою, ее увидят все, у кого есть скрипт",
		pf_empty_f = "Под фильтры ничего не подходит",
		pf_loading = "Загружаю пати",
		pf_wait = "Ждем инвайт от %s",
		pf_in = "Инвайт принят, ты в пати",
		pf_declined = "Хост отказал",
		pf_gone = "Пати уже нет",
		pf_err_full = "Пати уже полная",
		pf_err_rank = "Твой ранг не подходит этой пати",
		pf_err_busy = "Ты уже ждешь инвайт в другую пати",
		pf_err_mine = "Сначала закрой свою пати",
		pf_err_net = "Нет связи с сервером пати",
		pf_closed_full = "Пати собрана, она убрана из списка",
		pf_closed_leave = "Ты вышел из пати, она убрана из списка",
		pf_closed_find = "Ты начал поиск игры, пати убрана из списка",
		pf_joined_chat = "Party Finder: %s заходит к тебе в пати",
		pf_joined_log = "%s заходит",
		pf_form = "Новая пати",
		pf_form_sub = "Игроки заходят сами, скрипт сам шлет им инвайт",
		pf_f_mode = "Режим",
		pf_f_roles = "Кого ищешь",
		pf_anyone = "Любые",
		pf_f_spread = "Кого пускать по рангу",
		pf_spread_0 = "Близкий",
		pf_spread_1 = "Пошире",
		pf_spread_2 = "Любой",
		pf_range_all = "Пустим всех",
		pf_range_one = "Пустим только: %s",
		pf_range = "Пустим: от %s до %s",
		pf_f_lang = "Язык",
		pf_f_size = "Уже в пати",
		pf_mine_left = "Осталось %d мин",
		pf_slots = "%d из %d",
		pf_extend = "+10 мин",
		pf_close = "Закрыть пати",
		pf_mine_hint = "Пати висит в списке. Игроки заходят сами, тебе ничего жать не надо.",
		pf_mine_log = "Кто заходит",
		pf_mine_none = "Пока никого",
		pf_wait_title = "Заходим в пати",
		pf_wait_hint = "Скрипт хоста шлет инвайт, твой его принимает. Обычно пара секунд.",
		pf_p_rank = "Ранг",
		pf_p_rank_tip = "Берется из твоего профиля в Доте",
		pf_p_roles = "На чем играю",
		pf_p_roles_tip = "Нужно для фильтра по роли и уходит вместе с заявкой",
		pf_p_lang = "Язык пати",
		pf_p_data = "Скрипт отправляет на сервер пати твой Steam ID, ник, ранг и роли. Больше ничего.",
		pf_p_off = "Выключить поиск",
		pf_c_title = "Найти тиммейта",
		pf_c_text = "Когда поиск включен, скрипт отправляет на наш сервер пати твой Steam ID, ник, ранг и роли. Игроки с Party Finder видят твою пати и заходят в нее в один клик.",
		pf_c_on = "Включить",
		pf_norank = "Без ранга",
		pf_medal_1 = "Рекрут",
		pf_medal_2 = "Страж",
		pf_medal_3 = "Рыцарь",
		pf_medal_4 = "Герой",
		pf_medal_5 = "Легенда",
		pf_medal_6 = "Властелин",
		pf_medal_7 = "Божество",
		pf_medal_8 = "Титан",
		pf_role_1 = "Керри",
		pf_role_2 = "Мид",
		pf_role_3 = "Оффлейн",
		pf_role_4 = "Саппорт 4",
		pf_role_5 = "Саппорт 5",
		pf_rolel_1 = "керри",
		pf_rolel_2 = "мид",
		pf_rolel_3 = "оффлейн",
		pf_rolel_4 = "саппорт 4",
		pf_rolel_5 = "саппорт 5",
		pf_n_title = "Новая пати",
		pf_n_now = "только что",
		pf_link = "Открываю в браузере",
		pf_online = "Онлайн: %d",
		pf_notice = "Объявление",
		pf_err_banned = "Тебе закрыт доступ к поиску пати",
		pf_err_paused = "Поиск пати на паузе, загляни позже",
		pf_accent = "Цвет окна",
		pf_group_party = "Моя пати",
		pf_auto_extend = "Продлевать пати сама",
		pf_auto_extend_tip = "Сама добавляет 10 минут,\nпока ты в главном меню",
		pf_join_sound = "Звук, когда заходят",
		pf_join_chat = "Строка в чат, когда заходят",
		pf_note_time = "Сколько висит",
		pf_sec = "%d с",
		pf_note_side = "Сторона экрана",
		pf_side_right = "Справа",
		pf_side_left = "Слева",
		pf_note_snd = "Звук уведомления",
		pf_snd_1 = "Звон",
		pf_snd_2 = "Сообщение команды",
		pf_snd_3 = "Подсказка",
		pf_snd_4 = "Всплывашка",
		pf_snd_5 = "Предмет готов",
		pf_snd_6 = "Проверка готовности",
	},
})

local UI = localization.WrapLibrary(Menu)
local L = localization.Get
local JSON = require("assets.JSON")

local K = {
	CONFIG = "party_finder",
	VERSION = "1.1.0",
	URL = "https://bb-party.bravoyt11.workers.dev",
	TG = "https://t.me/renvain",
	EXTEND_LEFT = 120,
	EXTEND_GAP = 30,
	SOUNDS = { "tutorial_ui_ding_01", "ui_msg_received_team", "ui_tip_popup", "ui_message_popup_fast_01", "quickbuy_available", "ready_check_popup" },
	NET_TIMEOUT = 15,
	LIST = 10,
	HOST = 3,
	HOST_IDLE = 6,
	JOIN = 2,
	WAIT = 120,
	TTL = 600,
	MSG = 6,
	SPREAD = { 1, 2, 99 },
	LANGS = { "ru", "en" },
	MODES = 5,
	COOP = 4,
	CAPS = { [4] = 4 },
	AV_STEP = 1,
	AV_RETRY = 10,
	AV_BATCH = 10,
	AV_MIN = 100,
	MSG_INVITE = 4501,
	MSG_CREATED = 4502,
	MSG_ACCEPT = 4503,
	MSG_LEAVE = 4505,
	MSG_FIND = 7033,
	MSG_CARD = 7534,
	MSG_CARD_REPLY = 7535,
	STEAM_BASE = 76561197960265728,
	NOTE = 60,
	NOTE_MIN = 30,
	NOTE_MAX = 900,
	NOTE_FRESH = 240,
	NOTE_STACK = 3,
	SOUND_VOL = 0.3,
	ACCENT = { 127, 119, 221 },
	BASE_H = 1080,
	W = 880,
	H = 560,
	SIDE = 212,
	PAD = 24,
	ROW = 62,
	LIST_Y = 134,
	LOG_MAX = 5,
	TINTS = { { 59, 91, 219 }, { 161, 98, 7 }, { 15, 118, 110 }, { 109, 40, 217 }, { 190, 24, 93 }, { 8, 145, 178 } },
	G_FIND = "\u{f002}",
	G_USERS = "\u{f0c0}",
	G_USER = "\u{f007}",
	G_CLOSE = "\u{f00d}",
	G_SEND = "\u{f1d8}",
	G_PLUS = "\u{f067}",
	G_CLOCK = "\u{f017}",
	G_NOTICE = "\u{f0a1}",
}

local C = {
	WIN = { 25, 27, 31 },
	SIDE = { 19, 21, 24 },
	ROW = { 32, 35, 40 },
	CHIP = { 36, 39, 45 },
	CHIP_HOT = { 46, 50, 57 },
	LINE = { 39, 42, 48 },
	TEXT = { 238, 240, 242 },
	SOFT = { 184, 190, 196 },
	MUTED = { 143, 149, 156 },
	DIM = { 93, 99, 106 },
	ACC = { 127, 119, 221 },
	ACC_HOT = { 146, 139, 232 },
	INK = { 26, 21, 64 },
	ACC_SOFT = { 44, 41, 80 },
	ACC_TEXT = { 198, 193, 245 },
	GOOD = { 111, 214, 111 },
	BAD = { 232, 98, 90 },
	TG = { 124, 196, 238 },
	WHITE = { 255, 255, 255 },
}

local state = { clock = 0, dt = 0, buttons = {}, zones = {}, anim = {}, img = {}, swallow = false, draw_error = nil, tick_error = nil }
local win = { open = false, x = nil, y = nil, s = 1, tab = "find", drag = nil, scroll = 0, scroll_max = 0, list_box = nil }
local me = { ok = nil, rank = nil, rank_asked = false, roles = nil, lang = nil, version = nil, tg = nil, paused = false }
local pf = {
	list = {}, list_at = 0, next_list = 0, offline = false, own = nil, next_host = 0, invited = {}, waiting = {},
	join = nil, next_join = 0, msg = nil, msg_at = -100, log = {}, restored = false,
	form = { mode = 1, roles = 31, spread = 1, size = 1 },
	filter = nil,
}
local net = { busy = {}, seq = 0, pb = nil }
local av = { h = {}, need = {}, next = 0 }
local note = { next = 6, list = {}, seq = 0, last = nil, poll = nil, fresh = 0, hold = false, online = nil, notice = nil }
local PF = {}
local D = { ox = 0, oy = 0, s = 1, a = 1 }

local fonts = {
	r = Render.LoadFont("Inter", Enum.FontCreate.FONTFLAG_ANTIALIAS, Enum.FontWeight.NORMAL),
	m = Render.LoadFont("Inter", Enum.FontCreate.FONTFLAG_ANTIALIAS, Enum.FontWeight.MEDIUM),
	b = Render.LoadFont("Inter", Enum.FontCreate.FONTFLAG_ANTIALIAS, Enum.FontWeight.SEMIBOLD),
	icon = Render.LoadFont("FontAwesomeEx", Enum.FontCreate.FONTFLAG_ANTIALIAS, 400),
}

local ui = {}

do
	local tab = UI.Create("Scripts", "Scripts", "Party Finder")
	tab:Icon("\u{f0c0}")

	local page = tab:Create("Settings")
	local g_main = page:Create("pf_group_main", Enum.GroupSide.Left)
	local g_look = page:Create("pf_group_look", Enum.GroupSide.Right)

	ui.enable = g_main:Switch("pf_enable", true, "\u{f011}")
	ui.enable:ToolTip("pf_enable_tip")
	local g_gear = ui.enable:Gear("pf_gear_extra")
	ui.scale = g_gear:Slider("pf_scale", 80, 140, 100, "%d%%")
	ui.scale:Icon("\u{f065}")
	ui.accent = g_gear:ColorPicker("pf_accent", Color(127, 119, 221), "\u{f53f}")
	ui.debug = g_gear:Switch("pf_debug", false, "\u{f188}")
	ui.debug:ToolTip("pf_debug_tip")

	ui.key = g_main:Bind("pf_key", Enum.ButtonCode.KEY_NONE, "\u{f11c}")
	ui.key:ToolTip("pf_key_tip")
	ui.open = g_main:Button("pf_open", function() PF.show("find") end)
	ui.open:Icon("\u{f2d0}")
	ui.tg = g_main:Button("pf_tg_btn", function() PF.link() end)
	ui.tg:Icon("\u{f1d8}")

	ui.note = g_look:Switch("pf_note", true, "\u{f0f3}")
	ui.note:ToolTip("pf_note_tip")
	local g_note = ui.note:Gear("pf_gear_note")
	ui.note_sound = g_note:Switch("pf_note_sound", true, "\u{f028}")
	ui.note_snd = g_note:Combo("pf_note_snd", { "pf_snd_1", "pf_snd_2", "pf_snd_3", "pf_snd_4", "pf_snd_5", "pf_snd_6" }, 0)
	ui.note_snd:Icon("\u{f001}")
	ui.note_fit = g_note:Switch("pf_note_fit", true, "\u{f05b}")
	ui.note_time = g_note:Slider("pf_note_time", 4, 20, 8, function(v) return string.format(L("pf_sec"), v) end)
	ui.note_time:Icon("\u{f017}")
	ui.note_side = g_note:Combo("pf_note_side", { "pf_side_right", "pf_side_left" }, 0)
	ui.note_side:Icon("\u{f337}")

	local g_party = page:Create("pf_group_party", Enum.GroupSide.Right)
	ui.auto_extend = g_party:Switch("pf_auto_extend", true, "\u{f017}")
	ui.auto_extend:ToolTip("pf_auto_extend_tip")
	ui.join_sound = g_party:Switch("pf_join_sound", true, "\u{f0f3}")
	ui.join_chat = g_party:Switch("pf_join_chat", true, "\u{f075}")

	ui.key:Properties(L("pf_bind_name"))
end

local function refresh_disabled()
	local on = ui.enable:Get()
	ui.key:Disabled(not on)
	ui.open:Disabled(not on)
	ui.tg:Disabled(not on)
	ui.scale:Disabled(not on)
	ui.debug:Disabled(not on)
	ui.note:Disabled(not on)
	ui.note_sound:Disabled(not on or not ui.note:Get())
	ui.note_snd:Disabled(not on or not ui.note:Get() or not ui.note_sound:Get())
	ui.note_fit:Disabled(not on or not ui.note:Get())
	ui.note_time:Disabled(not on or not ui.note:Get())
	ui.note_side:Disabled(not on or not ui.note:Get())
	ui.accent:Disabled(not on)
	ui.auto_extend:Disabled(not on)
	ui.join_sound:Disabled(not on)
	ui.join_chat:Disabled(not on)
end

ui.enable:SetCallback(refresh_disabled, true)
ui.note:SetCallback(refresh_disabled)
ui.note_sound:SetCallback(refresh_disabled)

local function log(text)
	if ui.debug:Get() then
		Log.Write("[Party Finder] " .. text)
	end
end

local function decode(text)
	if type(text) ~= "string" or text == "" then return nil end
	local ok, data = pcall(JSON.decode, JSON, text)
	if ok then return data end
end

local function encode(data)
	local ok, text = pcall(JSON.encode, JSON, data)
	if ok then return text end
end

local function read_file(path)
	if not io or not io.open then return nil end
	local ok, f = pcall(io.open, path, "rb")
	if not ok or not f then return nil end
	local data = f:read("a")
	f:close()
	return data
end

local Cfg = { api = nil, data = nil, path = nil }

do
	local api = type(Config) == "table" and Config or nil
	local names = { "ReadInt", "WriteInt", "ReadString", "WriteString", "ReadFloat", "WriteFloat" }
	local ok = api ~= nil
	for _, n in ipairs(names) do
		if ok and type(api[n]) ~= "function" then ok = false end
	end
	if ok then
		Cfg.api = {}
		for _, n in ipairs(names) do Cfg.api[n] = api[n] end
	end
end

function Cfg.file()
	if Cfg.path == nil then
		local okd, dir = pcall(Engine.GetCheatDirectory)
		dir = okd and type(dir) == "string" and dir or ""
		if dir ~= "" and not dir:match("[\\/]$") then dir = dir .. "\\" end
		Cfg.path = dir ~= "" and (dir .. "images\\pf_settings.json") or false
	end
	return Cfg.path or nil
end

function Cfg.load()
	if Cfg.data then return Cfg.data end
	local path = Cfg.file()
	local data = path and decode(read_file(path) or "") or nil
	Cfg.data = type(data) == "table" and data or {}
	return Cfg.data
end

function Cfg.save()
	local path = Cfg.file()
	local text = path and encode(Cfg.data or {})
	if not text then return end
	local ok, f = pcall(io.open, path, "wb")
	if ok and f then
		f:write(text)
		f:close()
	end
end

function Cfg.read(kind, conf, key, def)
	if Cfg.api then
		local ok, v = pcall(Cfg.api["Read" .. kind], conf, key, def)
		if ok and v ~= nil then return v end
	end
	local v = Cfg.load()[conf .. "." .. key]
	if v == nil then return def end
	if kind == "String" then return tostring(v) end
	v = tonumber(v)
	if v == nil then return def end
	if kind == "Int" then return math.tointeger(v) or math.floor(v) end
	return v
end

function Cfg.write(kind, conf, key, value)
	if Cfg.api and pcall(Cfg.api["Write" .. kind], conf, key, value) then return end
	Cfg.load()[conf .. "." .. key] = value
	Cfg.save()
end

function Cfg.ReadInt(conf, key, def) return Cfg.read("Int", conf, key, def) end
function Cfg.ReadFloat(conf, key, def) return Cfg.read("Float", conf, key, def) end
function Cfg.ReadString(conf, key, def) return Cfg.read("String", conf, key, def) end
function Cfg.WriteInt(conf, key, value) Cfg.write("Int", conf, key, value) end
function Cfg.WriteFloat(conf, key, value) Cfg.write("Float", conf, key, value) end
function Cfg.WriteString(conf, key, value) Cfg.write("String", conf, key, value) end

local function mix(a, b, t)
	return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

local function in_game()
	local ok, v = pcall(Engine.IsInGame)
	return ok and v
end

function PF.palette()
	local c = ui.accent:Get()
	local acc = { c.r, c.g, c.b }
	if acc[1] + acc[2] + acc[3] < 30 then acc = K.ACCENT end
	if C.ACC[1] == acc[1] and C.ACC[2] == acc[2] and C.ACC[3] == acc[3] then return end
	C.ACC = acc
	C.ACC_HOT = mix(acc, C.WHITE, 0.15)
	C.ACC_SOFT = mix(C.WIN, acc, 0.3)
	C.ACC_TEXT = mix(acc, C.WHITE, 0.55)
	C.INK = mix(acc, { 0, 0, 0 }, 0.8)
end

function PF.play(i)
	local name = K.SOUNDS[(i or 0) + 1] or K.SOUNDS[1]
	local ok, err = pcall(Engine.PlayVol, "sounds/ui/" .. name .. ".vsnd_c", K.SOUND_VOL)
	if not ok then log("sound: " .. tostring(err)) end
end

function D.set(ox, oy, s, a)
	D.ox, D.oy, D.s, D.a = ox, oy, s, a or 1
end

function D.p(x, y)
	return Vec2(D.ox + x * D.s, D.oy + y * D.s)
end

function D.c(c, a)
	local v = math.floor(255 * (a or 1) * D.a + 0.5)
	return Color(math.floor(c[1] + 0.5), math.floor(c[2] + 0.5), math.floor(c[3] + 0.5), math.max(0, math.min(255, v)))
end

function D.rect(x, y, w, h, c, r, a)
	Render.FilledRect(D.p(x, y), D.p(x + w, y + h), D.c(c, a), (r or 0) * D.s, Enum.DrawFlags.RoundCornersAll)
end

function D.frame(x, y, w, h, c, r, a)
	Render.Rect(D.p(x, y), D.p(x + w, y + h), D.c(c, a), (r or 0) * D.s, Enum.DrawFlags.RoundCornersAll, D.s)
end

function D.dot(cx, cy, r, c, a)
	Render.FilledCircle(D.p(cx, cy), r * D.s, D.c(c, a))
end

function D.ring(cx, cy, r, c, a)
	Render.Circle(D.p(cx, cy), r * D.s, D.c(c, a), 1.2 * D.s)
end

function D.size(font, size, s)
	local v = Render.TextSize(font, size * D.s, s)
	return v.x / D.s, v.y / D.s
end

function D.text(font, size, s, x, y, c, align, a)
	s = tostring(s or "")
	if align then
		local w = D.size(font, size, s)
		if align == "right" then x = x - w elseif align == "center" then x = x - w / 2 end
	end
	Render.Text(font, size * D.s, s, D.p(x, y), D.c(c, a))
end

function D.mid(font, size, s, x, cy, c, align, a)
	local _, h = D.size(font, size, tostring(s or ""))
	D.text(font, size, s, x, cy - h / 2, c, align, a)
end

function D.glyph(g, size, cx, cy, c, a)
	local w, h = D.size(fonts.icon, size, g)
	Render.Text(fonts.icon, size * D.s, g, D.p(cx - w / 2, cy - h / 2), D.c(c, a))
end

function D.fit(font, size, s, maxw)
	s = tostring(s or "")
	if D.size(font, size, s) <= maxw then return s end
	local out = s
	while #out > 0 do
		local ok, pos = pcall(utf8.offset, out, -1)
		pos = ok and pos or #out
		out = out:sub(1, pos - 1)
		if D.size(font, size, out .. "…") <= maxw then return out .. "…" end
	end
	return "…"
end

function D.wrap(font, size, s, maxw)
	local lines, cur = {}, ""
	for word in tostring(s or ""):gmatch("%S+") do
		local try = cur == "" and word or (cur .. " " .. word)
		if cur ~= "" and D.size(font, size, try) > maxw then
			lines[#lines + 1] = cur
			cur = word
		else
			cur = try
		end
	end
	if cur ~= "" then lines[#lines + 1] = cur end
	return lines
end

function D.img(h, x, y, w, hh, r, gray, a)
	Render.Image(h, D.p(x, y), Vec2(w * D.s, hh * D.s), D.c(C.WHITE, a), (r or 0) * D.s, Enum.DrawFlags.RoundCornersAll, Vec2(0, 0), Vec2(1, 1), gray or 0)
end

function D.hot(x, y, w, h)
	return Input.IsCursorInRect(D.ox + x * D.s, D.oy + y * D.s, w * D.s, h * D.s)
end

function D.tw(key, target, speed)
	local v = state.anim[key]
	if v == nil then v = target end
	v = v + (target - v) * (1 - math.exp(-state.dt * (speed or 18)))
	if math.abs(v - target) < 0.002 then v = target end
	state.anim[key] = v
	return v
end

function D.hov(key, x, y, w, h)
	return D.tw("h_" .. key, D.hot(x, y, w, h) and 1 or 0, 20)
end

function D.btn(x, y, w, h, fn)
	if not fn then return end
	local list = state.buttons
	list[#list + 1] = { x = D.ox + x * D.s, y = D.oy + y * D.s, w = w * D.s, h = h * D.s, fn = fn }
end

function D.zone(x, y, w, h)
	state.zones[#state.zones + 1] = { x = D.ox + x * D.s, y = D.oy + y * D.s, w = w * D.s, h = h * D.s }
end

function D.image(path)
	local h = state.img[path]
	if h == nil then
		local ok, handle = pcall(Render.LoadImage, path)
		h = ok and handle or false
		state.img[path] = h
	end
	return h or nil
end

function D.chip(id, label, x, y, on, fn)
	local w = D.size(fonts.m, 12, label) + 22
	local hot = D.hov("chip" .. id, x, y, w, 28)
	local t = D.tw("chip_on" .. id, on and 1 or 0, 20)
	D.rect(x, y, w, 28, mix(mix(C.CHIP, C.CHIP_HOT, hot), C.ACC_SOFT, t), 6)
	D.mid(fonts.m, 12, label, x + 11, y + 14, mix(C.SOFT, C.ACC_TEXT, t))
	D.btn(x, y, w, 28, fn)
	return w
end

function D.button(id, label, x, y, w, h, fn, kind)
	local hot = fn and D.hov("btn" .. id, x, y, w, h) or 0
	if kind == "ghost" then
		D.rect(x, y, w, h, mix(C.CHIP, C.CHIP_HOT, hot), 6)
		D.mid(fonts.b, 13, label, x + w / 2, y + h / 2, fn and C.TEXT or C.DIM, "center")
	else
		D.rect(x, y, w, h, fn and mix(C.ACC, C.ACC_HOT, hot) or C.CHIP, 6)
		D.mid(fonts.b, 13, label, x + w / 2, y + h / 2, fn and C.INK or C.DIM, "center")
	end
	D.btn(x, y, w, h, fn)
end

function D.medal(x, y, size, r)
	r = math.floor(tonumber(r) or 0)
	local m, star = r // 10, r % 10
	if m < 0 or m > 8 then m, star = 0, 0 end
	local h = D.image(string.format("panorama/images/rank_tier_icons/rank%d_psd.vtex_c", m))
	if h then D.img(h, x, y, size, size, 0) end
	if m >= 1 and m <= 7 and star >= 1 and star <= 7 then
		local p = D.image(string.format("panorama/images/rank_tier_icons/pip%d_psd.vtex_c", star))
		if p then D.img(p, x, y, size, size, 0) end
	end
end

function D.tint(key)
	local sum = 0
	key = tostring(key or "?")
	for i = 1, #key do sum = (sum * 31 + key:byte(i)) % 997 end
	return K.TINTS[sum % #K.TINTS + 1]
end

function D.avatar(sid, name, cx, cy, r)
	local h = sid and PF.avatar(sid)
	if h then
		D.img(h, cx - r, cy - r, r * 2, r * 2, r)
		return
	end
	D.dot(cx, cy, r, D.tint(sid or name))
	local s = tostring(name or "?")
	local ok, pos = pcall(utf8.offset, s, 2)
	local first = s:sub(1, ((ok and pos) or (#s + 1)) - 1)
	if first ~= "" then D.mid(fonts.b, r * 0.8, first:upper(), cx, cy, C.TEXT, "center") end
end

function PF.cfg_int(key, def)
	return Cfg.ReadInt(K.CONFIG, key, def)
end

function PF.ok()
	if me.ok == nil then me.ok = PF.cfg_int("ok", 0) == 1 end
	return me.ok
end

function PF.sid()
	local ok, sid = pcall(GC.GetSteamID)
	sid = ok and tostring(sid or "") or ""
	if sid:match("^7656119%d%d%d%d%d%d%d%d%d%d$") then return sid end
	return nil
end

function PF.name()
	local ok, name = pcall(Steam.GetPersonaName)
	return ok and type(name) == "string" and name ~= "" and name or "?"
end

function PF.lang()
	if me.lang then return me.lang end
	local saved = Cfg.ReadString(K.CONFIG, "lang", "")
	if saved == "ru" or saved == "en" then
		me.lang = saved
	else
		local ok, lang = pcall(Steam.GetGameLanguage)
		me.lang = ok and lang == "russian" and "ru" or "en"
	end
	return me.lang
end

function PF.roles()
	if not me.roles then
		local v = PF.cfg_int("roles", 31)
		me.roles = (v >= 1 and v <= 31) and v or 31
	end
	return me.roles
end

function PF.my_role()
	local mask = PF.roles()
	if mask == 31 then return 0 end
	for p = 1, 5 do
		if mask & (1 << (p - 1)) ~= 0 then return p end
	end
	return 0
end

function PF.filters()
	if not pf.filter then
		local raw = PF.cfg_int("filter", 5)
		local mode = PF.cfg_int("fmode", -1)
		local lang = Cfg.ReadString(K.CONFIG, "flang", "")
		pf.filter = {
			rank = raw & 1 ~= 0, role = raw & 2 ~= 0, full = raw & 4 ~= 0,
			mode = (mode >= 0 and mode < K.MODES) and mode or nil,
			lang = (lang == "ru" or lang == "en") and lang or nil,
		}
	end
	return pf.filter
end

function PF.save_filters()
	local f = PF.filters()
	Cfg.WriteInt(K.CONFIG, "filter", (f.rank and 1 or 0) | (f.role and 2 or 0) | (f.full and 4 or 0))
	Cfg.WriteInt(K.CONFIG, "fmode", f.mode or -1)
	Cfg.WriteString(K.CONFIG, "flang", f.lang or "")
end

function PF.say(key, arg)
	pf.msg = arg and string.format(L(key), arg) or L(key)
	pf.msg_at = state.clock
	log("say: " .. pf.msg)
end

function PF.link(url)
	local js = ("$.DispatchEvent(%q, %q)"):format("ExternalBrowserGoToURL", url or me.tg or K.TG)
	local ok, res = pcall(Engine.RunScript, js)
	if not (ok and res) then pcall(Engine.RunScript, js, "Hud") end
	PF.say("pf_link")
end

function PF.show(tab)
	win.open = true
	if tab then win.tab = tab end
	pf.next_list = 0
	state.anim.win = state.anim.win or 0
end

function PF.toggle()
	if win.open then win.open = false else PF.show() end
end

function PF.proto()
	if net.pb == nil then
		local ok, pb = pcall(require, "protobuf")
		net.pb = ok and pb or false
	end
	return net.pb or nil
end

function PF.gc(name, data, id)
	local pb = PF.proto()
	if not pb then return false end
	local ok, req = pcall(pb.encodeFromJSON, name, encode(data))
	if not ok or not req then return false end
	log("gc send " .. name)
	return pcall(GC.SendMessage, req.binary, id, req.size)
end

function PF.read(name, buffer, size)
	local pb = PF.proto()
	if not pb or not buffer then return nil end
	local ok, text = pcall(pb.decodeToJSON, name, buffer, size)
	return ok and decode(text) or nil
end

function PF.req(method, path, body, done)
	local key = method .. path:match("^/[%w/]+")
	local since = net.busy[key]
	if since and state.clock - since < K.NET_TIMEOUT + 5 then return end
	net.busy[key] = state.clock
	net.seq = net.seq + 1
	local opts = { timeout = K.NET_TIMEOUT }
	opts.headers = {}
	if body then
		opts.headers["Content-Type"] = "application/json"
		opts.data = encode(body)
	end
	local ok, sent = pcall(HTTP.Request, method, K.URL .. path, opts, function(res)
		net.busy[key] = nil
		local data = type(res) == "table" and decode(res.response) or nil
		local code = type(res) == "table" and tonumber(res.code) or 0
		if code ~= 200 then log(method .. " " .. path .. " -> " .. tostring(code)) end
		local okd, err = pcall(done, type(data) == "table" and data or {}, code or 0)
		if not okd then Log.Write("[Party Finder] " .. path .. ": " .. tostring(err)) end
	end, "pf" .. net.seq)
	if not ok or sent == false then
		net.busy[key] = nil
		pf.offline = true
	end
end

function PF.ask_rank()
	if me.rank_asked then return end
	local sid = PF.sid()
	if not sid then return end
	me.rank_asked = true
	PF.gc("CMsgClientToGCGetProfileCard", { account_id = math.tointeger(tonumber(sid)) - K.STEAM_BASE }, K.MSG_CARD)
end

function PF.fits(p)
	if not me.rank or not p.rank then return true end
	local spread = K.SPREAD[(tonumber(p.spread) or 2) + 1] or 99
	return math.abs(me.rank // 10 - math.floor(tonumber(p.rank) or 0) // 10) <= spread
end

function PF.rank_label(r)
	r = math.floor(tonumber(r) or 0)
	local m, star = r // 10, r % 10
	if m < 1 or m > 8 then return L("pf_norank") end
	if m == 8 or star == 0 then return L("pf_medal_" .. m) end
	return L("pf_medal_" .. m) .. " " .. star
end

function PF.medal_name(m)
	if m < 1 or m > 8 then return L("pf_norank") end
	return L("pf_medal_" .. m)
end

function PF.range_text(spread)
	local d = K.SPREAD[(spread or 2) + 1] or 99
	if d >= 8 then return L("pf_range_all") end
	local m = (me.rank or 0) // 10
	local lo, hi = math.max(0, m - d), math.min(8, m + d)
	if lo == hi then return string.format(L("pf_range_one"), PF.medal_name(lo)) end
	return string.format(L("pf_range"), PF.medal_name(lo), PF.medal_name(hi))
end

function PF.role_list(mask, lower)
	mask = math.floor(tonumber(mask) or 31)
	if mask == 31 or mask == 0 then return L("pf_any") end
	local out = {}
	for p = 1, 5 do
		if mask & (1 << (p - 1)) ~= 0 then out[#out + 1] = L((lower and "pf_rolel_" or "pf_role_") .. p) end
	end
	return table.concat(out, ", ")
end

function PF.cap(m)
	return K.CAPS[math.floor(tonumber(m) or 0)] or 5
end

function PF.coop(m)
	return math.floor(tonumber(m) or -1) == K.COOP
end

function PF.need(p, mine)
	if PF.coop(p.mode) then return L("pf_coop") end
	return string.format(L(mine and "pf_we" or "pf_they"), PF.role_list(p.roles, true))
end

function PF.mode_name(m)
	m = math.floor(tonumber(m) or 0)
	if m < 0 or m >= K.MODES then m = 0 end
	return L("pf_mode_" .. m)
end

function PF.save()
	local own = pf.own
	if not own then
		Cfg.WriteString(K.CONFIG, "own", "")
		return
	end
	local left = math.max(0, math.floor(own.ends - state.clock))
	Cfg.WriteString(K.CONFIG, "own", table.concat({ own.token, own.id, os.time() + left, own.mode, own.roles, own.lang or "en", PF.sid() or "0" }, "|"))
end

function PF.restore()
	if pf.restored then return end
	pf.restored = true
	local raw = Cfg.ReadString(K.CONFIG, "own", "")
	local token, id, epoch, mode, roles, lang, sid = raw:match("^(%x+)|(%x+)|(%d+)|(%d+)|(%d+)|(%a+)|(%d+)$")
	local left = epoch and (tonumber(epoch) - os.time()) or 0
	if not token or left < 20 or sid ~= PF.sid() then return end
	pf.own = { token = token, id = id, ends = state.clock + left, size = 1, mode = tonumber(mode), roles = tonumber(roles), lang = lang }
	pf.next_host = 0
	log("restored own party " .. id)
end

function PF.close(key)
	local own = pf.own
	if not own then return end
	pf.own = nil
	pf.next_list = 0
	PF.save()
	PF.req("POST", "/close", { token = own.token }, function() end)
	if key then PF.say(key) end
	log("party closed")
end

function PF.path(sid)
	local dir = Engine.GetCheatDirectory() or ""
	if dir ~= "" and not dir:match("[\\/]$") then dir = dir .. "\\" end
	return dir .. "images\\pf_av_" .. sid .. ".b64"
end

function PF.load_avatar(sid, b64)
	if not b64 then b64 = read_file(PF.path(sid)) end
	if type(b64) ~= "string" or #b64 < K.AV_MIN then return nil end
	local svg = '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="64" height="64" viewBox="0 0 64 64"><image width="64" height="64" xlink:href="data:image/jpeg;base64,' .. b64 .. '"/></svg>'
	local ok, handle = pcall(Render.LoadSvgString, svg, Vec2(64, 64), "pfav" .. sid)
	if ok and type(handle) == "number" and handle > 0 then return handle end
	return nil
end

function PF.avatar(sid)
	sid = tostring(sid)
	local h = av.h[sid]
	if h then return h end
	if h == false then return nil end
	local id = math.tointeger(tonumber(sid))
	local okp, sh = false, nil
	if id then okp, sh = pcall(Steam.GetProfilePictureBySteamId, id, false) end
	if okp and type(sh) == "number" and sh > 0 then
		av.h[sid] = sh
		return sh
	end
	local disk = PF.load_avatar(sid)
	av.h[sid] = disk or false
	if not disk and sid:match("^%d+$") then av.need[sid] = true end
	return disk
end

function PF.fetch_avatars()
	if state.clock < av.next or not next(av.need) then return end
	av.next = state.clock + K.AV_STEP
	local ids = {}
	for sid in pairs(av.need) do
		if #ids < K.AV_BATCH then ids[#ids + 1] = sid end
	end
	for _, sid in ipairs(ids) do av.need[sid] = nil end
	PF.req("GET", "/avatars?ids=" .. table.concat(ids, ","), nil, function(data, code)
		if code ~= 200 then
			for _, sid in ipairs(ids) do
				if av.h[sid] == false then av.h[sid] = nil end
			end
			av.next = state.clock + K.AV_RETRY
			return
		end
		for sid, b64 in pairs(data) do
			if type(sid) == "string" and sid:match("^%d+$") and type(b64) == "string" and #b64 > K.AV_MIN then
				local okb, fb = pcall(io.open, PF.path(sid), "wb")
				if okb and fb then
					fb:write(b64)
					fb:close()
				end
				av.h[sid] = PF.load_avatar(sid, b64) or false
			end
		end
	end)
end

function PF.err(code, data)
	local e = data and data.error
	if e == "full" then return PF.say("pf_err_full") end
	if e == "rank" then return PF.say("pf_err_rank") end
	if e == "busy" then return PF.say("pf_err_busy") end
	if e == "gone" then return PF.say("pf_gone") end
	if e == "banned" then return PF.say("pf_err_banned") end
	if e == "paused" then return PF.say("pf_err_paused") end
	PF.say("pf_err_net")
end

function PF.create()
	local f = pf.form
	local sid = PF.sid()
	if not sid then return PF.say("pf_err_net") end
	if me.paused then return PF.say("pf_err_paused") end
	if pf.join then return PF.say("pf_err_busy") end
	local lang = PF.lang()
	local roles = PF.coop(f.mode) and 31 or f.roles
	local size = math.max(1, math.min(PF.cap(f.mode) - 1, f.size))
	PF.req("POST", "/party", { sid = sid, name = PF.name(), rank = me.rank or 0, mode = f.mode, roles = roles, lang = lang, spread = f.spread, auto = true, size = size }, function(data, code)
		if code ~= 200 or not data.token then return PF.err(code, data) end
		pf.own = { id = data.id, token = data.token, ends = state.clock + K.TTL, size = size, mode = f.mode, roles = roles, lang = lang, members = { sid } }
		pf.invited, pf.waiting, pf.log = {}, {}, {}
		pf.next_host, pf.next_list = 0, 0
		PF.save()
		log("party created " .. tostring(data.id))
	end)
end

function PF.extend()
	local own = pf.own
	if not own then return end
	PF.req("POST", "/extend", { token = own.token }, function(data, code)
		if code ~= 200 or pf.own ~= own then return end
		local left = tonumber(data.expires) and tonumber(data.now) and (tonumber(data.expires) - tonumber(data.now))
		if left then
			own.ends = state.clock + left
			PF.save()
		end
	end)
end

function PF.join(id, name)
	local sid = PF.sid()
	if not sid then return PF.say("pf_err_net") end
	if pf.own then return PF.say("pf_err_mine") end
	if me.paused then return PF.say("pf_err_paused") end
	if pf.join then return PF.say("pf_err_busy") end
	PF.req("POST", "/join", { party = id, sid = sid, name = PF.name(), rank = me.rank or 0, role = PF.my_role() }, function(data, code)
		if code ~= 200 or not data.id then return PF.err(code, data) end
		pf.join = { id = data.id, secret = data.secret, party = id, name = tostring(name or "?"), ends = state.clock + K.WAIT }
		pf.next_join = state.clock + K.JOIN
		log("join request " .. tostring(data.id) .. " to " .. tostring(id))
	end)
end

function PF.notice_push(n)
	note.seq = note.seq + 1
	local key = "note" .. note.seq
	table.insert(note.list, 1, { key = key, at = state.clock, kind = "notice", text = tostring(n.text or "") })
	log("notice " .. tostring(n.id))
	state.anim[key .. "a"], state.anim[key .. "y"] = 0, 0
	while #note.list > K.NOTE_STACK do table.remove(note.list) end
end

function PF.note_push(p)
	note.seq = note.seq + 1
	local key = "note" .. note.seq
	local line = PF.mode_name(p.mode) .. " · " .. PF.rank_label(p.rank)
	local lang = tostring(p.lang or ""):upper()
	if lang ~= "" then line = line .. " · " .. lang end
	table.insert(note.list, 1, {
		key = key, at = state.clock, id = p.id, rank = tonumber(p.rank) or 0, name = tostring(p.name or "?"),
		line = line, need = PF.need(p), fits = PF.fits(p),
	})
	state.anim[key .. "a"], state.anim[key .. "y"] = 0, 0
	while #note.list > K.NOTE_STACK do table.remove(note.list) end
end

function PF.note_tick()
	if in_game() then return end
	if state.clock < note.next then return end
	note.next = state.clock + (note.poll or K.NOTE)
	if PF.ok() then PF.ask_rank() end
	PF.req("GET", "/latest?v=" .. K.VERSION .. "&modes=" .. K.MODES, nil, function(data, code)
		if code ~= 200 then return end
		local poll = tonumber(data.poll)
		if poll then note.poll = math.max(K.NOTE_MIN, math.min(K.NOTE_MAX, poll)) end
		local list = type(data.parties) == "table" and data.parties or {}
		if note.last == nil then note.last = tonumber(Cfg.ReadString(K.CONFIG, "note_at", "")) or 0 end
		local srv = tonumber(data.now) or 0
		local watching = win.open and win.tab == "find"
		local top, shown, fresh = note.last, 0, 0
		for i = #list, 1, -1 do
			local p = list[i]
			local at = type(p) == "table" and type(p.id) == "string" and tonumber(p.at) or 0
			local own = pf.own ~= nil and pf.own.id == p.id
			if at > 0 and not own and srv - at <= K.NOTE_FRESH then fresh = fresh + 1 end
			if at > note.last then
				top = math.max(top, at)
				local fits = not ui.note_fit:Get() or PF.fits(p)
				if ui.note:Get() and srv - at <= K.NOTE_FRESH and not watching and not own and fits then
					PF.note_push(p)
					shown = shown + 1
				end
			end
		end
		note.fresh = fresh
		note.online = tonumber(data.online)
		me.paused = data.paused == true
		local tg = type(data.tg) == "string" and data.tg or ""
		me.tg = tg:match("^https://t%.me/[%w_%+/%-]+$") and tg or nil
		local nt = type(data.notice) == "table" and data.notice or nil
		note.notice = nt and type(nt.text) == "string" and nt.text ~= "" and nt or nil
		if note.notice then
			local id = math.floor(tonumber(note.notice.id) or 0)
			local seen = tonumber(Cfg.ReadString(K.CONFIG, "notice_seen", "")) or 0
			if id > seen then
				Cfg.WriteString(K.CONFIG, "notice_seen", string.format("%d", id))
				PF.notice_push(note.notice)
				shown = shown + 1
			end
		end
		if top > note.last then
			note.last = top
			Cfg.WriteString(K.CONFIG, "note_at", string.format("%.0f", top))
		end
		if shown > 0 and ui.note:Get() and ui.note_sound:Get() then PF.play(ui.note_snd:Get()) end
	end)
end

function PF.tick()
	PF.note_tick()
	if not PF.ok() then return end
	PF.restore()
	local now = state.clock
	local open = win.open and not in_game()
	if open then
		PF.ask_rank()
		PF.fetch_avatars()
	end
	if open and win.tab == "find" and now >= pf.next_list then
		pf.next_list = now + K.LIST
		PF.req("GET", "/parties?modes=" .. K.MODES, nil, function(data, code)
			if code ~= 200 then
				pf.offline = true
				return
			end
			pf.offline = false
			pf.list = type(data.parties) == "table" and data.parties or {}
			pf.list_at = state.clock
		end)
	end
	local own = pf.own
	if own and now >= own.ends then
		pf.own = nil
		PF.save()
		own = nil
	end
	if own and ui.auto_extend:Get() and not in_game() and own.ends - now < K.EXTEND_LEFT and now >= (pf.next_extend or 0) then
		pf.next_extend = now + K.EXTEND_GAP
		PF.extend()
	end
	if own and now >= pf.next_host then
		pf.next_host = now + (open and K.HOST or K.HOST_IDLE)
		PF.req("GET", "/host?token=" .. own.token, nil, function(data, code)
			if pf.own ~= own then return end
			if code == 404 then
				pf.own = nil
				PF.save()
				return
			end
			if code ~= 200 then return end
			if type(data.members) == "table" then own.members = data.members end
			if type(data.party) == "table" then
				own.size = tonumber(data.party.size) or own.size
				local left = tonumber(data.party.expires) and tonumber(data.now) and (tonumber(data.party.expires) - tonumber(data.now))
				if left then own.ends = state.clock + left end
			end
			if (own.size or 1) >= PF.cap(own.mode) then return PF.close("pf_closed_full") end
			for _, j in ipairs(type(data.joins) == "table" and data.joins or {}) do
				if type(j) == "table" and j.status == "wait" and not pf.invited[j.id] then
					pf.invited[j.id] = true
					pf.waiting[tostring(j.sid)] = { id = j.id, name = j.name }
					local body = { steam_id = j.sid }
					if me.version then body.client_version = me.version end
					PF.gc("CMsgInviteToParty", body, K.MSG_INVITE)
					log("invite " .. tostring(j.name))
				end
			end
		end)
	end
	local join = pf.join
	if join and now >= join.ends then
		pf.join = nil
		PF.say("pf_gone")
		join = nil
	end
	if join and now >= pf.next_join then
		pf.next_join = now + K.JOIN
		PF.req("GET", "/status?id=" .. join.id .. "&secret=" .. join.secret, nil, function(data, code)
			if pf.join ~= join then return end
			if code == 404 then
				pf.join = nil
				PF.say("pf_gone")
				return
			end
			if data.status == "no" then
				pf.join = nil
				PF.say("pf_declined")
			elseif data.status == "invited" and type(data.group) == "string" and data.group ~= "" then
				local body = { party_id = data.group, accept = true }
				if me.version then body.client_version = me.version end
				PF.gc("CMsgPartyInviteResponse", body, K.MSG_ACCEPT)
				pf.join = nil
				PF.say("pf_in")
			end
		end)
	end
end

function PF.on_gc(msg)
	local kind = msg.msg_type
	if msg.binary_buffer_send and kind == K.MSG_INVITE then
		local data = PF.read("CMsgInviteToParty", msg.binary_buffer_send, msg.size)
		local v = data and tonumber(data.client_version)
		if v and v > 0 then me.version = math.tointeger(v) end
	elseif msg.binary_buffer_recv and kind == K.MSG_CREATED then
		local data = PF.read("CMsgInvitationCreated", msg.binary_buffer_recv, msg.size)
		local sid = data and tostring(data.steam_id or "")
		local w = sid and pf.waiting[sid]
		if w and pf.own and data.group_id then
			pf.waiting[sid] = nil
			local own = pf.own
			PF.req("POST", "/invited", { token = own.token, join = w.id, group = tostring(data.group_id) }, function(_, code)
				if code ~= 200 then return end
				pf.next_host, pf.next_list = 0, 0
				table.insert(pf.log, 1, { name = tostring(w.name or "?"), sid = sid, at = os.time() })
				while #pf.log > K.LOG_MAX do table.remove(pf.log) end
				if ui.join_chat:Get() then pcall(Chat.Print, "ConsoleChat", string.format(L("pf_joined_chat"), tostring(w.name or "?"))) end
				if ui.join_sound:Get() then PF.play(1) end
			end)
		end
	elseif msg.binary_buffer_send and (kind == K.MSG_LEAVE or kind == K.MSG_FIND) and pf.own then
		PF.close(kind == K.MSG_FIND and "pf_closed_find" or "pf_closed_leave")
	elseif msg.binary_buffer_recv and kind == K.MSG_CARD_REPLY and me.rank_asked and not me.rank then
		local data = PF.read("CMsgDOTAProfileCard", msg.binary_buffer_recv, msg.size)
		local sid = PF.sid()
		if data and sid and tonumber(data.account_id) == math.tointeger(tonumber(sid)) - K.STEAM_BASE then
			me.rank = math.tointeger(tonumber(data.rank_tier) or 0) or 0
			log("rank " .. tostring(me.rank))
		end
	end
end

function PF.rows()
	local f = PF.filters()
	local rows, mine = {}, nil
	local own = pf.own
	for _, p in ipairs(pf.list) do
		if type(p) == "table" and type(p.id) == "string" then
			if own and p.id == own.id then
				if type(p.members) == "table" then own.members = p.members end
				mine = p
			else
				local size = tonumber(p.size) or 1
				local ok = true
				if f.rank and not PF.fits(p) then ok = false end
				if f.role and (math.floor(tonumber(p.roles) or 31) & PF.roles()) == 0 then ok = false end
				if f.full and size >= PF.cap(p.mode) then ok = false end
				if f.mode and math.floor(tonumber(p.mode) or -1) ~= f.mode then ok = false end
				if f.lang and p.lang ~= f.lang then ok = false end
				if ok then rows[#rows + 1] = p end
			end
		end
	end
	table.sort(rows, function(a, b)
		local fa, fb = PF.fits(a), PF.fits(b)
		if fa ~= fb then return fa end
		local sa, sb = tonumber(a.size) or 1, tonumber(b.size) or 1
		if sa ~= sb then return sa > sb end
		return (tonumber(a.expires) or 0) > (tonumber(b.expires) or 0)
	end)
	if own then
		local sid = PF.sid() or ""
		table.insert(rows, 1, {
			id = own.id, sid = sid, name = PF.name(), rank = me.rank or 0, mode = own.mode, roles = own.roles,
			lang = own.lang, size = own.size or 1, members = (mine and mine.members) or own.members or { sid }, mine = true,
		})
	end
	return rows
end

function PF.draw_side(h)
	D.rect(0, 0, K.SIDE, h, C.SIDE, 10)
	D.rect(K.SIDE - 10, 0, 10, h, C.SIDE, 0)
	D.text(fonts.b, 17, "Party Finder", 24, 22, C.TEXT)
	local nav = {
		{ "find", K.G_FIND, L("pf_nav_find"), win.count and tostring(win.count) or nil },
		{ "mine", K.G_USERS, L("pf_nav_mine"), nil, pf.own ~= nil or pf.join ~= nil },
		{ "profile", K.G_USER, L("pf_nav_profile") },
	}
	for i, n in ipairs(nav) do
		local y = 66 + (i - 1) * 42
		local on = win.tab == n[1]
		local hot = D.hov("nav" .. n[1], 12, y, K.SIDE - 24, 36)
		local t = D.tw("nav_on" .. n[1], on and 1 or 0, 20)
		if hot > 0.01 or t > 0.01 then D.rect(12, y, K.SIDE - 24, 36, mix(C.ROW, C.ACC_SOFT, t), 6, math.max(hot, t)) end
		D.glyph(n[2], 13, 34, y + 18, mix(C.MUTED, C.ACC_TEXT, t))
		D.mid(fonts.m, 14, n[3], 54, y + 18, mix(C.SOFT, C.TEXT, t))
		if n[4] then D.mid(fonts.m, 12, n[4], K.SIDE - 26, y + 18, C.MUTED, "right") end
		if n[5] then D.dot(K.SIDE - 30, y + 18, 4, C.ACC) end
		D.btn(12, y, K.SIDE - 24, 36, function()
			if win.tab ~= n[1] then win.scroll = 0 end
			win.tab = n[1]
			pf.next_list = 0
		end)
	end
	local by = h - 156
	if note.notice then
		local ny = 66 + #nav * 42 + 18
		local lines = D.wrap(fonts.r, 12, note.notice.text, K.SIDE - 64)
		local max = math.max(1, math.floor((by - 16 - ny - 30) / 17))
		while #lines > max do
			table.remove(lines)
			if #lines == max then lines[max] = D.fit(fonts.r, 12, lines[max] .. "…", K.SIDE - 64) end
		end
		D.rect(16, ny, K.SIDE - 32, 34 + #lines * 17, C.ACC_SOFT, 8, 0.6)
		D.glyph(K.G_NOTICE, 11, 32, ny + 17, C.ACC_TEXT)
		D.text(fonts.b, 12, L("pf_notice"), 46, ny + 10, C.ACC_TEXT)
		for i, l in ipairs(lines) do D.text(fonts.r, 12, l, 26, ny + 28 + (i - 1) * 17, C.SOFT) end
	end
	D.rect(20, by, K.SIDE - 40, 1, C.LINE)
	local sid = PF.sid()
	D.avatar(sid, PF.name(), 38, by + 34, 16)
	D.text(fonts.b, 13, D.fit(fonts.b, 13, PF.name(), K.SIDE - 84), 62, by + 18, C.TEXT)
	local sub = PF.rank_label(me.rank)
	if PF.roles() ~= 31 then sub = sub .. " · " .. PF.role_list(PF.roles(), true) end
	D.text(fonts.r, 11, D.fit(fonts.r, 11, sub, K.SIDE - 84), 62, by + 36, C.MUTED)
	if note.online then
		D.dot(28, by + 72, 3.5, C.GOOD)
		D.text(fonts.m, 12, string.format(L("pf_online"), note.online), 38, by + 64, C.SOFT)
	end
	D.text(fonts.r, 12, string.format(L("pf_open_n"), #pf.list), 24, by + 84, C.MUTED)
	local ty = by + 110
	local tw = D.size(fonts.m, 12, L("pf_tg")) + 22
	local hot = D.hov("tg", 18, ty, tw + 8, 24)
	D.glyph(K.G_SEND, 11, 30, ty + 12, C.TG, 0.8 + hot * 0.2)
	D.mid(fonts.m, 12, L("pf_tg"), 44, ty + 12, mix(C.TG, C.TEXT, hot * 0.5))
	D.btn(18, ty, tw + 8, 24, function() PF.link() end)
end

function PF.draw_header(x, w, title)
	D.text(fonts.b, 19, title, x, 22, C.TEXT)
	local cx = x + w - 32
	local hot = D.hov("close", cx, 16, 32, 32)
	if hot > 0.01 then D.rect(cx, 16, 32, 32, C.CHIP, 6, hot) end
	D.glyph(K.G_CLOSE, 14, cx + 16, 32, mix(C.MUTED, C.TEXT, hot))
	D.btn(cx, 16, 32, 32, function() win.open = false end)
	return cx
end

function PF.draw_strip(x, y, w)
	local text, wait = nil, false
	if pf.join then
		text, wait = string.format(L("pf_wait"), pf.join.name), true
	elseif pf.msg and state.clock - pf.msg_at < K.MSG then
		text = pf.msg
	end
	local t = D.tw("strip", text and 1 or 0, 16)
	if t < 0.01 then return end
	if text then win.strip_text, win.strip_wait = text, wait end
	D.rect(x, y, w, 42, C.ROW, 8, t)
	local tx = x + 16
	if win.strip_wait then
		for i = 0, 2 do
			local ph = (math.sin(state.clock * 6 - i * 0.8) + 1) / 2
			D.dot(x + 20 + i * 9, y + 21, 3, C.ACC, t * (0.35 + 0.65 * ph))
		end
		tx = x + 50
	end
	D.mid(fonts.m, 13, D.fit(fonts.m, 13, win.strip_text or "", w - (tx - x) - 16), tx, y + 21, C.TEXT, nil, t)
end

function PF.draw_find(x, w, h)
	local cx = PF.draw_header(x, w, L("pf_nav_find"))
	if not pf.own then
		local bw = D.size(fonts.b, 13, L("pf_create")) + 32
		D.button("create", L("pf_create"), cx - bw - 10, 16, bw, 32, function()
			win.tab = "mine"
		end)
	end
	local f = PF.filters()
	local fx, fy = x, 64
	fx = fx + D.chip("frank", L("pf_f_rank"), fx, fy, f.rank, function() f.rank = not f.rank PF.save_filters() end) + 6
	fx = fx + D.chip("frole", L("pf_f_role"), fx, fy, f.role, function() f.role = not f.role PF.save_filters() end) + 6
	D.chip("ffull", L("pf_f_full"), fx, fy, f.full, function() f.full = not f.full PF.save_filters() end)
	local lx = x + w
	for li = #K.LANGS, 1, -1 do
		local lg = K.LANGS[li]
		lx = lx - (D.size(fonts.m, 12, lg:upper()) + 22)
		D.chip("fl" .. lg, lg:upper(), lx, fy, f.lang == lg, function()
			f.lang = f.lang ~= lg and lg or nil
			PF.save_filters()
		end)
		lx = lx - 6
	end
	fx, fy = x, 98
	fx = fx + D.chip("fm_all", L("pf_f_all"), fx, fy, f.mode == nil, function() f.mode = nil PF.save_filters() end) + 6
	for m = 0, K.MODES - 1 do
		fx = fx + D.chip("fm" .. m, L("pf_mode_" .. m), fx, fy, f.mode == m, function()
			f.mode = f.mode ~= m and m or nil
			PF.save_filters()
		end) + 6
	end
	local rows = PF.rows()
	local others = #rows - ((rows[1] and rows[1].mine) and 1 or 0)
	win.count = others
	local strip = (pf.join or (pf.msg and state.clock - pf.msg_at < K.MSG)) and 54 or 0
	local top, bottom = K.LIST_Y, h - 16 - strip
	local view = bottom - top
	win.list_box = { x = D.ox + x * D.s, y = D.oy + top * D.s, w = w * D.s, h = view * D.s }
	if #rows == 0 then
		local msg = L("pf_empty")
		if pf.list_at == 0 and not pf.offline then
			msg = L("pf_loading")
		elseif pf.offline then
			msg = L("pf_err_net")
		elseif #pf.list > 0 then
			msg = L("pf_empty_f")
		end
		D.text(fonts.b, 15, msg, x + w / 2, top + 70, C.SOFT, "center")
		if msg == L("pf_empty") then
			D.text(fonts.r, 13, L("pf_empty_hint"), x + w / 2, top + 96, C.MUTED, "center")
			if not pf.own then
				local bw = D.size(fonts.b, 13, L("pf_create")) + 40
				D.button("create2", L("pf_create"), x + (w - bw) / 2, top + 130, bw, 36, function() win.tab = "mine" end)
			end
		end
	end
	local total = #rows * K.ROW
	win.scroll_max = math.max(0, total - view)
	win.scroll = math.max(0, math.min(win.scroll_max, win.scroll))
	local sc = D.tw("scroll", win.scroll, 16)
	Render.PushClip(D.p(x - 4, top), D.p(x + w + 4, bottom), true)
	for i, p in ipairs(rows) do
		local ry = top + (i - 1) * K.ROW - sc
		if ry > bottom then break end
		if ry + K.ROW >= top then
			PF.draw_row(p, x, ry, w, ry >= top - 1 and ry + K.ROW - 6 <= bottom + 1)
		end
	end
	Render.PopClip()
	if win.scroll_max > 0 then
		local bh = math.max(24, view * view / total)
		local by = top + (view - bh) * (sc / win.scroll_max)
		D.rect(x + w + 8, by, 3, bh, C.LINE, 2)
	end
	PF.draw_strip(x, h - 16 - 42, w)
end

function PF.draw_row(p, x, y, w, live)
	local rh = K.ROW - 6
	local mine = p.mine
	local fits = mine or PF.fits(p)
	local cap = PF.cap(p.mode)
	local size = math.max(1, math.min(cap, math.floor(tonumber(p.size) or 1)))
	local hot = live and D.hov("row" .. p.id, x, y, w, rh) or 0
	D.rect(x, y, w, rh, mine and C.ACC_SOFT or C.ROW, 8, mine and 0.55 or (0.55 + hot * 0.45))
	local a = fits and 1 or 0.45
	local members = type(p.members) == "table" and p.members or { p.sid }
	D.avatar(members[1] or p.sid, p.name, x + 32, y + rh / 2, 18)
	local tx = x + 62
	local right = x + w - 200
	local name = tostring(p.name or "?")
	D.text(fonts.b, 14, D.fit(fonts.b, 14, name, right - tx - 50), tx, y + 10, C.TEXT, nil, a)
	if mine then
		local nw = D.size(fonts.b, 14, D.fit(fonts.b, 14, name, right - tx - 50))
		D.text(fonts.m, 11, L("pf_yours"), tx + nw + 8, y + 12, C.ACC_TEXT)
	end
	D.medal(tx - 2, y + 29, 18, p.rank)
	local info = PF.rank_label(p.rank) .. " · " .. PF.mode_name(p.mode) .. " · " .. tostring(p.lang or ""):upper() .. " · " .. PF.need(p, mine)
	D.text(fonts.r, 12, D.fit(fonts.r, 12, info, right - tx - 22), tx + 20, y + 31, C.MUTED, nil, a)
	local sx = x + w - 196 + (5 - cap) * 13
	for k = 1, cap do
		D.rect(sx + (k - 1) * 13, y + rh / 2 - 5, 10, 10, k <= size and C.ACC or C.CHIP, 3, k <= size and a or 1)
	end
	local bx = x + w - 104
	if mine then
		D.button("rowopen" .. p.id, L("pf_open_mine"), bx, y + rh / 2 - 16, 92, 32, live and function() win.tab = "mine" end or nil, "ghost")
	elseif size >= cap then
		D.mid(fonts.m, 12, L("pf_full"), x + w - 14, y + rh / 2, C.DIM, "right")
	elseif not fits then
		D.mid(fonts.m, 12, L("pf_rank_no"), x + w - 14, y + rh / 2, C.DIM, "right")
	else
		local can = live and not pf.join and not pf.own
		D.button("rowjoin" .. p.id, L("pf_join"), bx, y + rh / 2 - 16, 92, 32, can and function() PF.join(p.id, p.name) end or nil)
	end
end

function PF.draw_form(x, w, h)
	local f = pf.form
	D.text(fonts.r, 13, L("pf_form_sub"), x, 58, C.MUTED)
	local y = 92
	local function label(key)
		D.text(fonts.m, 12, L(key), x, y, C.MUTED)
		y = y + 22
	end
	label("pf_f_mode")
	local fx = x
	for m = 0, K.MODES - 1 do
		fx = fx + D.chip("cm" .. m, L("pf_mode_" .. m), fx, y, f.mode == m, function()
			f.mode = m
			if PF.coop(m) then f.spread = 2 end
		end) + 6
	end
	y = y + 44
	local coop = PF.coop(f.mode)
	local cap = PF.cap(f.mode)
	if f.size >= cap then f.size = cap - 1 end
	label("pf_f_roles")
	fx = x
	if coop then
		D.mid(fonts.r, 13, L("pf_coop_roles"), x, y + 14, C.DIM)
	else
		fx = fx + D.chip("cr_any", L("pf_anyone"), fx, y, f.roles == 31, function() f.roles = 31 end) + 6
		for p = 1, 5 do
			local bit = 1 << (p - 1)
			fx = fx + D.chip("cr" .. p, L("pf_role_" .. p), fx, y, f.roles ~= 31 and f.roles & bit ~= 0, function()
				f.roles = f.roles == 31 and bit or (f.roles ~ bit)
				if f.roles == 0 then f.roles = 31 end
			end) + 6
		end
	end
	y = y + 44
	label("pf_f_spread")
	fx = x
	for s = 0, 2 do
		fx = fx + D.chip("cs" .. s, L("pf_spread_" .. s), fx, y, f.spread == s, function() f.spread = s end) + 6
	end
	D.mid(fonts.r, 12, D.fit(fonts.r, 12, PF.range_text(f.spread), x + w - fx - 8), fx + 8, y + 14, C.DIM)
	y = y + 44
	local col = x + 260
	D.text(fonts.m, 12, L("pf_f_lang"), x, y, C.MUTED)
	D.text(fonts.m, 12, L("pf_f_size"), col, y, C.MUTED)
	y = y + 22
	fx = x
	for _, lg in ipairs(K.LANGS) do
		fx = fx + D.chip("cl" .. lg, lg:upper(), fx, y, PF.lang() == lg, function()
			me.lang = lg
			Cfg.WriteString(K.CONFIG, "lang", lg)
		end) + 6
	end
	fx = col
	for n = 1, cap - 1 do
		fx = fx + D.chip("cz" .. n, tostring(n), fx, y, f.size == n, function() f.size = n end) + 6
	end
	y = y + 56
	local can = not pf.join
	D.button("form_create", L("pf_create"), x, y, 180, 40, can and PF.create or nil)
end

function PF.draw_mine(x, w, h)
	PF.draw_header(x, w, pf.own and L("pf_nav_mine") or (pf.join and L("pf_wait_title") or L("pf_form")))
	local own = pf.own
	if not own then
		if pf.join then
			local lines = D.wrap(fonts.r, 13, L("pf_wait_hint"), w)
			for i, l in ipairs(lines) do D.text(fonts.r, 13, l, x, 58 + (i - 1) * 20, C.MUTED) end
			PF.draw_strip(x, 70 + #lines * 20, w)
			return
		end
		PF.draw_form(x, w, h)
		PF.draw_strip(x, h - 16 - 42, w)
		return
	end
	local members = own.members or { PF.sid() }
	local cap = PF.cap(own.mode)
	local size = math.max(own.size or 1, #members)
	local y = 64
	D.rect(x, y, w, 132, C.ROW, 10, 0.6)
	for k = 1, cap do
		local cx = x + 52 + (k - 1) * 74
		if k <= size then
			local sid = members[k]
			D.avatar(sid, k == 1 and PF.name() or "?", cx, y + 46, 26)
		else
			D.ring(cx, y + 46, 26, C.LINE)
			D.glyph(K.G_PLUS, 12, cx, y + 46, C.DIM)
		end
	end
	D.text(fonts.b, 14, string.format(L("pf_slots"), math.min(cap, size), cap), x + 418, y + 28, C.TEXT)
	local left = math.max(0, math.ceil((own.ends - state.clock) / 60))
	D.glyph(K.G_CLOCK, 11, x + 424, y + 58, C.MUTED)
	D.text(fonts.r, 12, string.format(L("pf_mine_left"), left), x + 436, y + 50, C.MUTED)
	local info = PF.mode_name(own.mode) .. " · " .. tostring(own.lang or ""):upper() .. " · " .. PF.need(own, true)
	D.text(fonts.r, 13, D.fit(fonts.r, 13, info, w - 40), x + 20, y + 98, C.SOFT)
	y = y + 148
	D.button("extend", L("pf_extend"), x, y, 120, 36, PF.extend, "ghost")
	D.button("close_party", L("pf_close"), x + 130, y, 150, 36, function() PF.close() end, "ghost")
	y = y + 56
	local lines = D.wrap(fonts.r, 13, L("pf_mine_hint"), w)
	for i, l in ipairs(lines) do D.text(fonts.r, 13, l, x, y + (i - 1) * 20, C.MUTED) end
	y = y + #lines * 20 + 18
	D.text(fonts.m, 12, L("pf_mine_log"), x, y, C.MUTED)
	y = y + 24
	if #pf.log == 0 then
		D.text(fonts.r, 13, L("pf_mine_none"), x, y, C.DIM)
	end
	for i, e in ipairs(pf.log) do
		local ly = y + (i - 1) * 30
		D.avatar(e.sid, e.name, x + 12, ly + 11, 11)
		D.mid(fonts.m, 13, string.format(L("pf_joined_log"), e.name), x + 32, ly + 11, C.TEXT)
		D.mid(fonts.r, 12, os.date("%H:%M", e.at), x + w, ly + 11, C.DIM, "right")
	end
	PF.draw_strip(x, h - 16 - 42, w)
end

function PF.draw_profile(x, w, h)
	PF.draw_header(x, w, L("pf_nav_profile"))
	local y = 66
	D.text(fonts.m, 12, L("pf_p_rank"), x, y, C.MUTED)
	y = y + 22
	D.medal(x - 4, y - 4, 52, me.rank)
	D.text(fonts.b, 16, PF.rank_label(me.rank), x + 56, y + 6, C.TEXT)
	D.text(fonts.r, 12, L("pf_p_rank_tip"), x + 56, y + 28, C.DIM)
	y = y + 66
	D.text(fonts.m, 12, L("pf_p_roles"), x, y, C.MUTED)
	y = y + 22
	local mask = PF.roles()
	local fx = x
	fx = fx + D.chip("pr_any", L("pf_anyone"), fx, y, mask == 31, function()
		me.roles = 31
		Cfg.WriteInt(K.CONFIG, "roles", 31)
	end) + 6
	for p = 1, 5 do
		local bit = 1 << (p - 1)
		fx = fx + D.chip("pr" .. p, L("pf_role_" .. p), fx, y, mask ~= 31 and mask & bit ~= 0, function()
			local v = mask == 31 and bit or (mask ~ bit)
			if v == 0 then v = 31 end
			me.roles = v
			Cfg.WriteInt(K.CONFIG, "roles", v)
		end) + 6
	end
	y = y + 34
	D.text(fonts.r, 12, L("pf_p_roles_tip"), x, y, C.DIM)
	y = y + 34
	D.text(fonts.m, 12, L("pf_p_lang"), x, y, C.MUTED)
	y = y + 22
	fx = x
	for _, lg in ipairs(K.LANGS) do
		fx = fx + D.chip("pl" .. lg, lg:upper(), fx, y, PF.lang() == lg, function()
			me.lang = lg
			Cfg.WriteString(K.CONFIG, "lang", lg)
		end) + 6
	end
	y = y + 56
	D.rect(x, y, w, 1, C.LINE)
	y = y + 18
	local lines = D.wrap(fonts.r, 12, L("pf_p_data"), w)
	for i, l in ipairs(lines) do D.text(fonts.r, 12, l, x, y + (i - 1) * 18, C.DIM) end
	y = y + #lines * 18 + 14
	D.button("off", L("pf_p_off"), x, y, D.size(fonts.b, 13, L("pf_p_off")) + 32, 34, function()
		PF.close()
		me.ok = false
		Cfg.WriteInt(K.CONFIG, "ok", 0)
	end, "ghost")
end

function PF.draw_consent(x, w, h)
	PF.draw_header(x, w, L("pf_nav_find"))
	local cy = h / 2 - 70
	D.glyph(K.G_USERS, 28, x + w / 2, cy - 30, C.ACC)
	D.text(fonts.b, 20, L("pf_c_title"), x + w / 2, cy, C.TEXT, "center")
	local lines = D.wrap(fonts.r, 14, L("pf_c_text"), math.min(w, 460))
	for i, l in ipairs(lines) do D.text(fonts.r, 14, l, x + w / 2, cy + 40 + (i - 1) * 22, C.MUTED, "center") end
	D.button("consent", L("pf_c_on"), x + (w - 180) / 2, cy + 60 + #lines * 22, 180, 42, function()
		me.ok = true
		Cfg.WriteInt(K.CONFIG, "ok", 1)
		pf.next_list, note.next = 0, 0
		PF.ask_rank()
	end)
end

function PF.draw_window(screen, s)
	local t = D.tw("win", win.open and 1 or 0, 18)
	if t < 0.01 then
		win.box, win.list_box = nil, nil
		return
	end
	local W, H = K.W * s, K.H * s
	if not win.x then
		local sx = Cfg.ReadInt(K.CONFIG, "win_x", -1)
		local sy = Cfg.ReadInt(K.CONFIG, "win_y", -1)
		win.x = sx >= 0 and sx or (screen.x - W) / 2
		win.y = sy >= 0 and sy or (screen.y - H) / 2
	end
	win.x = math.max(0, math.min(screen.x - W, win.x))
	win.y = math.max(0, math.min(screen.y - H, win.y))
	win.s = s
	D.set(win.x, win.y + (1 - t) * 10 * s, s, t)
	win.box = { x = win.x, y = win.y, w = W, h = H }
	if win.open then D.zone(0, 0, K.W, K.H) end
	D.rect(0, 0, K.W, K.H, C.WIN, 10)
	PF.draw_side(K.H)
	local x = K.SIDE + K.PAD
	local w = K.W - x - K.PAD
	win.list_box = nil
	if not PF.ok() then
		PF.draw_consent(x, w, K.H)
	elseif win.tab == "mine" then
		PF.draw_mine(x, w, K.H)
	elseif win.tab == "profile" then
		PF.draw_profile(x, w, K.H)
	else
		PF.draw_find(x, w, K.H)
	end
	if not win.open then state.buttons = {} end
end

function PF.draw_notes(screen, s)
	local list = note.list
	if #list == 0 then return end
	local w, h, step = 340, 84, 92
	local left = ui.note_side:Get() == 1
	local x0 = left and 24 * s or screen.x - (w + 24) * s
	local show = ui.note_time:Get()
	local hold = note.hold
	note.hold = false
	local slot, i = 0, 1
	while i <= #list do
		local n = list[i]
		if hold then n.at = n.at + state.dt end
		local life = n.kind == "notice" and (n.closed and 0 or math.huge) or show
		local on = state.clock - n.at < life
		local vis = D.tw(n.key .. "a", on and 1 or 0, 12)
		local row = D.tw(n.key .. "y", slot, 14)
		if on then slot = slot + 1 end
		if not on and vis < 0.01 then
			table.remove(list, i)
		else
			D.set(x0 + (1 - vis) * (left and -24 or 24) * s, (96 + row * step) * s, s, vis)
			if on then D.zone(0, 0, w, h) end
			D.rect(0, 0, w, h, C.WIN, 10, 0.97)
			if on and D.hot(0, 0, w, h) then note.hold = true end
			if n.kind == "notice" then
				D.dot(36, 42, 22, C.ACC_SOFT)
				D.glyph(K.G_NOTICE, 15, 36, 42, C.ACC_TEXT)
				D.text(fonts.m, 11, L("pf_notice"), 72, 12, C.MUTED)
				local lines = D.wrap(fonts.r, 12, n.text, w - 72 - 34)
				while #lines > 3 do table.remove(lines) end
				for li, l in ipairs(lines) do D.text(fonts.r, 12, l, 72, 30 + (li - 1) * 16, C.TEXT) end
				if on then
					D.btn(0, 0, w, h, function() n.closed = true end)
					D.glyph(K.G_CLOSE, 11, w - 18, 18, C.DIM)
				end
			else
			D.medal(12, 18, 48, n.rank)
			D.text(fonts.m, 11, L("pf_n_title") .. " · " .. L("pf_n_now"), 72, 12, C.MUTED)
			D.text(fonts.b, 14, D.fit(fonts.b, 14, n.name, w - 72 - 104), 72, 28, C.TEXT)
			D.text(fonts.r, 12, D.fit(fonts.r, 12, n.line, w - 72 - 104), 72, 48, C.MUTED)
			D.text(fonts.r, 12, D.fit(fonts.r, 12, n.need, w - 72 - 104), 72, 64, C.DIM)
			if on then
				D.btn(0, 0, w, h, function()
					for _, o in ipairs(list) do o.at = -1000 end
					PF.show("find")
				end)
				local hx = D.hov(n.key .. "x", w - 30, 6, 24, 24)
				D.glyph(K.G_CLOSE, 11, w - 18, 18, mix(C.DIM, C.TEXT, hx))
				D.btn(w - 30, 6, 24, 24, function() n.at = -1000 end)
				local can = PF.ok() and n.fits and not pf.own and not pf.join
				if can then
					D.button(n.key .. "j", L("pf_join"), w - 94, h - 42, 80, 30, function()
						for _, o in ipairs(list) do o.at = -1000 end
						PF.join(n.id, n.name)
						PF.show("find")
					end)
				end
			end
			end
			i = i + 1
		end
	end
end

function PF.drag_tick()
	local down = Input.IsKeyDown(Enum.ButtonCode.KEY_MOUSE1, true)
	local mx, my = Input.GetCursorPos()
	if win.drag then
		if down then
			win.x = win.drag.x + mx - win.drag.mx
			win.y = win.drag.y + my - win.drag.my
		else
			win.drag = nil
			Cfg.WriteInt(K.CONFIG, "win_x", math.floor(win.x))
			Cfg.WriteInt(K.CONFIG, "win_y", math.floor(win.y))
		end
	end
end

local function in_box(b, mx, my)
	return b and mx >= b.x and my >= b.y and mx <= b.x + b.w and my <= b.y + b.h
end

function PF.over()
	local mx, my = Input.GetCursorPos()
	for _, z in ipairs(state.zones) do
		if in_box(z, mx, my) then return true end
	end
	return false
end

function PF.click()
	local mx, my = Input.GetCursorPos()
	local list = state.buttons
	for i = #list, 1, -1 do
		local b = list[i]
		if in_box(b, mx, my) then
			local ok, err = pcall(b.fn)
			if not ok then Log.Write("[Party Finder] click: " .. tostring(err)) end
			return
		end
	end
	local b = win.box
	if b and win.open and in_box({ x = b.x, y = b.y, w = b.w, h = 60 * win.s }, mx, my) then
		win.drag = { mx = mx, my = my, x = win.x, y = win.y }
	end
end

local function frame()
	state.buttons, state.zones = {}, {}
	if ui.key:IsPressed() and not Input.IsInputCaptured() and not in_game() then PF.toggle() end
	if in_game() then
		win.box, win.list_box = nil, nil
		return
	end
	PF.palette()
	local screen = Render.ScreenSize()
	local s = math.max(0.5, screen.y / K.BASE_H) * ui.scale:Get() / 100
	PF.drag_tick()
	PF.draw_window(screen, s)
	PF.draw_notes(screen, s)
end

local script = {}

function script.OnFrame()
	local dt = math.min(0.1, GlobalVars.GetAbsFrameTime() or 0)
	state.dt = dt
	state.clock = state.clock + dt
	if not ui.enable:Get() then
		win.box, win.list_box = nil, nil
		state.buttons, state.zones = {}, {}
		return
	end
	local ok, err = pcall(frame)
	if not ok and err ~= state.draw_error then
		state.draw_error = err
		Log.Write("[Party Finder] draw: " .. tostring(err))
	end
	local okt, errt = pcall(PF.tick)
	if not okt and errt ~= state.tick_error then
		state.tick_error = errt
		Log.Write("[Party Finder] tick: " .. tostring(errt))
	end
end

function script.OnGCMessage(msg)
	if ui.enable:Get() and type(msg) == "table" then
		local ok, err = pcall(PF.on_gc, msg)
		if not ok then log("gc: " .. tostring(err)) end
	end
	return true
end

function script.OnKeyEvent(data)
	if not ui.enable:Get() then return true end
	local key, event = data.key, data.event
	local down = event == Enum.EKeyEvent.EKeyEvent_KEY_DOWN
	if key == Enum.ButtonCode.KEY_ESCAPE and win.open and down and not Input.IsInputCaptured() and not in_game() then
		win.open = false
		return false
	end
	if key == Enum.ButtonCode.KEY_MWHEELUP or key == Enum.ButtonCode.KEY_MWHEELDOWN then
		local mx, my = Input.GetCursorPos()
		if win.open and in_box(win.box, mx, my) then
			if win.list_box and in_box(win.list_box, mx, my) and event ~= Enum.EKeyEvent.EKeyEvent_KEY_UP then
				win.scroll = math.max(0, math.min(win.scroll_max, win.scroll + (key == Enum.ButtonCode.KEY_MWHEELUP and -1 or 1) * K.ROW))
			end
			return false
		end
		return true
	end
	if key ~= Enum.ButtonCode.KEY_MOUSE1 and key ~= Enum.ButtonCode.KEY_MOUSE2 then return true end
	if down then
		if not PF.over() then return true end
		if key == Enum.ButtonCode.KEY_MOUSE1 then PF.click() end
		state.swallow = true
		return false
	end
	if event == Enum.EKeyEvent.EKeyEvent_KEY_UP and state.swallow then
		state.swallow = false
		return false
	end
	return true
end

return script
