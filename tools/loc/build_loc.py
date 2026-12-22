#!/usr/bin/env python3
"""Generate src/sr4_loc_data.c/.h and src/sr4_ui_i18n_data.c/.h: localization tables.

Sources:
  * D:\\sr4-re\\extracted\\relected\\misc\\*_us.le_strings  (US tag hashes/text,
    used to verify that every translated tag really exists in the game data);
  * the translation dictionaries below (tag -> Ukrainian, raw English -> Ukrainian,
    and English -> fr/de/it/es/pl/ru/jp for the mod's own UI strings).

Tag hash = CrcVolition(tag.lower()) as used by sr_hv.exe (`get_localized_crc_for_tag`
0x4b5920 -> `loc_get` 0x4b5570). The runtime hook in src/sr4_loc.c returns the
Ukrainian wide string for a matching hash when sr4fix.ini [ui] language=uk.
`UI_I18N` is emitted to g_sr4_ui_i18n[] for sr4_ui_i18n_lookup() (src/sr4_ui_i18n.c),
which serves the mod's custom UI strings in every selectable language.

Usage: python tools/loc/build_loc.py [--check]
"""
from __future__ import annotations

import argparse
import glob
import os
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MISC_DIR = Path(r"D:\sr4-re\extracted\relected\misc")

# Tag -> Ukrainian text. Tags are verified against the extracted US strings.
UA_TAGS: dict[str, str] = {
    'COOP_MENU_INVITE': 'ЗАПРОСИТИ ДРУГА',
    'COOP_MENU_KICK': 'ВИГНАТИ ГРАВЦЯ',
    'COOP_MENU_PRIVACY': 'ПРИВАТНІСТЬ',
    'COOP_MENU_OPEN': 'ВІДКРИТО ДЛЯ ВСІХ',
    'COOP_MENU_FRIENDS_ONLY': 'ЛИШЕ ДРУЗІ',
    'COOP_MENU_PRIVATE': 'ПРИВАТНА',
    'COOP_MENU_FRIENDLY_FIRE': 'ВОГОНЬ ПО СВОЇХ',
    'COOP_MENU_FULL_DAMAGE': 'ПОВНА ШКОДА',
    'COOP_MENU_LIGHT_DAMAGE': 'ЗМЕНШЕНА ШКОДА',
    'MENU_NONE': 'НЕМАЄ',
    'PLT_MENU_VIEW_PARTNER_GAMERCARD': 'КАРТКА ГРАВЦЯ',
    'EPIC_COOP_MENU_DISABLE_XPLAY': 'ПОШУК ГРИ МІЖ МАГАЗИНАМИ',
    'EPIC_COOP_MENU_XPLAY_ENABLED': 'УВІМКНУТИ КРОСПЛЕЙ',
    'EPIC_COOP_MENU_XPLAY_DISABLED': 'ВИМКНУТИ КРОСПЛЕЙ',
    'MAINMENU_CHECK_MESSAGES': 'ПОВІДОМЛЕННЯ',
    'MAINMENU_COOP': 'КООПЕРАЦІЯ',
    'MAINMENU_ONLINE_GAME': 'МЕРЕЖЕВА ГРА',
    'MAINMENU_SYSLINK_TITLE': 'ЛОКАЛЬНА МЕРЕЖА',
    'MAINMENU_LDN_TITLE': 'ЛОКАЛЬНА ГРА',
    'MENU_BACK': 'НАЗАД',
    'MENU_RESTORE_DEFAULTS': 'СКИНУТИ НАЛАШТУВАННЯ',
    'MULTI_FIND_GAMES': 'ЗНАЙТИ ГРУ',
    'MULTI_JOIN_FRIEND': 'ПРИЄДНАТИСЯ ДО ДРУГА',
    'MENU_SEARCHING': 'ПОШУК...',
    'MENU_NO_GAMES_FOUND': 'ІГОР НЕ ЗНАЙДЕНО',
    'MENU_NO_FRIENDS_FOUND': 'ДРУЗІВ НЕ ЗНАЙДЕНО',
    'MENU_REFRESH_SYSLINK': 'ОНОВИТИ',
    'MULTI_MATCHMAKING': 'ПОШУК ГРИ',
    'MULTI_MATCHMAKING_EPIC': 'ПОШУК ГРИ',
    'MULTI_EOS_LINK_ACCOUNT': "ПОВ'ЯЗАТИ АКАУНТ",
    'MULTI_EOS_UNLINK_ACCOUNT': "ВІД'ЄДНАТИ АКАУНТ",
    'MAINMENU_CONTINUE': 'ПРОДОВЖИТИ',
    'MAINMENU_NEW': 'НОВА ГРА',
    'OPTIONS_MENU_DEFAULTS_TITLE': 'СКИНУТИ НАЛАШТУВАННЯ?',
    'OPTIONS_MENU_DEFAULTS_DESC': 'Скинути параметри до типових?',
    'MENU_TITLE_NOTICE': 'ПОВІДОМЛЕННЯ',
    'MENU_TITLE_WARNING': 'ПОПЕРЕДЖЕННЯ',
    'CONTROL_CANCEL': 'СКАСУВАТИ',
    'CONTROL_KICK_PLAYER': 'ВИГНАТИ ГРАВЦЯ',
    'CONTROL_START_GAME': 'ПОЧАТИ ГРУ',
    'COOP_LOBBY_COOP_START': 'ПОЧАТИ КООПЕРАТИВНУ ГРУ',
    'COOP_LOBBY_JOINED': '{0}\nприєднався до гри.',
    'COOP_LOBBY_JOINING': '{0}\nприєднується до гри.',
    'COOP_LOBBY_LEFT': '{0}\nпокинув гру.',
    'COOP_LOBBY_QUIT': 'ПОВЕРНУТИСЯ ДО ГОЛОВНОГО МЕНЮ',
    'COOP_LOBBY_START_GAME': 'ПОЧАТИ ОДНООСІБНУ ГРУ',
    'COOP_LOBBY_WAITING': 'ОЧІКУВАННЯ ГРАВЦЯ...',
    'COOP_LOBBY_WAITING_FOR_HOST': 'Очікування, поки {0}\nпочне гру.',
    'INVITE_FAILED_BODY': 'Не вдалося надіслати запрошення до {0}.',
    'INVITE_FAILED_TITLE': 'НЕ ВДАЛОСЯ ЗАПРОСИТИ',
    'MP_INVITE_SENT_BODY': 'Запрошення надіслано до {0}.',
    'MP_INVITE_SENT_TITLE': 'ЗАПРОШЕННЯ НАДІСЛАНО',
    'SAVELOAD_SAVE_GAME': 'ЗБЕРЕГТИ ГРУ',
    'SAVELOAD_LOAD_GAME': 'ЗАВАНТАЖИТИ ГРУ',
    'PAUSE_MENU_OPTIONS': 'НАЛАШТУВАННЯ',
    'PAUSE_MENU_COOP': 'КООПЕРАЦІЯ',
    'SYSTEM_PAUSED': 'ПАУЗА',
    'PAUSE_MENU_QUIT_TITLE': 'ВИЙТИ З ГРИ?',
    'MULTI_NOT_SIGNED_IN': 'Щоб скористатися цією функцією, увійдіть у профіль.',
    'NO_NETWORK_CONNECTION': 'Для цієї функції потрібне підключення до мережі.',
    'NOT_LOGGED_IN_EPIC': 'Щоб скористатися цією функцією, увійдіть в акаунт Epic.',
    'NOT_LOGGED_IN': 'Щоб скористатися цією функцією, увійдіть у систему.',
    'MENU_COOP_CONNECTION_ERROR': "СТАЛАСЯ ПОМИЛКА З'ЄДНАННЯ",
    'QUIT_GAME_TEXT_FULL': 'Ви справді хочете вийти з гри?\n(Весь незбережений прогрес буде втрачено.)',
    'COOP_SINGLE_PLAYER_KICK_MSG': 'Початок одиночної гри викине гравця, що приєднався. Продовжити?',
    'CONTROL_CONTINUE': 'ПРОДОВЖИТИ',
    'CONTROL_NO': 'НІ',
    'CONTROL_YES': 'ТАК',
    'COOP_DISCONNECT': "Натисніть {MAP_MENU_CLOSE_IMG}, щоб від'єднатися.",
    'DIALOG_PAUSE_DISCONNECT_PROMPT': "Ви впевнені, що хочете від'єднатися?",
    'DIALOG_PAUSE_START_TO_DISCONNECT': "Гравець у кооперативі поставив гру на паузу.\nНатисніть {MAP_MENU_CLOSE_IMG}, щоб від'єднатися.",
    'COOP_OPTIONS': 'НАЛАШТУВАННЯ КООПЕРАЦІЇ',
    'MENU_XBOX_PARTY_INVITE': 'НАДІСЛАТИ ЗАПРОШЕННЯ ДО ГРУПИ',
    'PLT_MENU_VIEW_GAMERCARD': 'КАРТКА ГРАВЦЯ',
    'MAINMENU_CAMPAIGN': 'КАМПАНІЯ',
    'SL_LOGIN_DISPLAY': 'Ви увійшли як {0}',
    'DIALOG_COOP_DLC_TITLE': 'НЕМАЄ ОНЛАЙН-ПЕРЕПУСТКИ',
    'DIALOG_COOP_DLC_BODY': 'У вас немає онлайн-перепустки. Перейдіть на головний екран і зайдіть до магазину завантажуваного контенту, щоб придбати її або активувати код.',
    'DLC_COOP_DLC_MAIN_BODY': 'У вас немає онлайн-перепустки, потрібної для кооперативної гри. Активуйте код зараз або перейдіть до магазину, щоб придбати її.',
    'EPIC_DLG_UNLINK_CONFIRM_BODY': "Ви впевнені, що хочете від'єднати акаунт Epic?",
    'EPIC_DLG_UNLINK_CONFIRM_BODY_STEAM': "Ваш акаунт Steam можна від'єднати лише на сайті Epic. Перейти туди зараз?",
    'GO_DLC_STORE': 'ПЕРЕЙТИ ДО МАГАЗИНУ DLC',
    'MAIN_MENU_COOP_EPIC_LINK_HINT_GOG': "Пов'яжіть акаунт Epic, щоб грати з друзями з магазину Epic та Steam.",
    'MAIN_MENU_COOP_EPIC_LINK_HINT_STEAM': "Пов'яжіть акаунт Epic, щоб грати з друзями з магазину Epic та GOG.",
    'MAIN_MENU_COOP_EPIC_ONLINE_HINT_GOG': "Запрошуйте друзів або шукайте гру. Щоб запросити друзів не з GOG, перейдіть до «Пов'язати акаунт».",
    'MAIN_MENU_COOP_EPIC_ONLINE_HINT_STEAM': "Запрошуйте друзів або шукайте гру. Щоб запросити друзів не зі Steam, перейдіть до «Пов'язати акаунт».",
    'MULTI_GAMETYPE_1': 'ЛОКАЛЬНА МЕРЕЖА',
    'MULTI_GAMETYPE_LDN': 'ЛОКАЛЬНА ГРА',
    'REDEEM_CODE': 'АКТИВУВАТИ КОД',
    'MAINMENU_CREDITS': 'ТИТРИ',
    'MAINMENU_DIGITAL_MANUAL': 'ЦИФРОВИЙ ПОСІБНИК',
    'MAINMENU_DIGITAL_MANUAL_TEXT': 'Перейдіть на цей сайт, щоб відкрити безкоштовний цифровий посібник Saints Row IV. \n \n www.saintsrow.com \n',
    'MAINMENU_EXTRAS': 'ДОДАТКОВО',
    'MAINMENU_OPTIONS': 'НАЛАШТУВАННЯ',
    'GAME_LOADING': 'ЗАВАНТАЖЕННЯ',
    'DLT_CASUAL': 'ДЛЯ ЗАДОВОЛЕННЯ',
    'DLT_DESC_CASUAL': 'Вам подобається розправлятися з ворогами у власному темпі.',
    'DLT_DESC_HARDCORE': 'Вам подобається відчуття небезпеки.',
    'DLT_DESC_NORMAL': 'Вам подобається грати так, як було задумано.',
    'DLT_HARDCORE': 'ХАРДКОР',
    'DLT_NORMAL': 'НОРМАЛЬНА',
    'MAINMENU_NEW_GAME_DIFF_HDR': 'СКЛАДНІСТЬ',
    'GAME_INSTALL_INCOMPLETE_LOAD': 'Гра ще не встановлена повністю. Спробуйте пізніше.',
    'GAME_INSTALL_INCOMPLETE_TITLE': 'ВСТАНОВЛЕННЯ ГРИ НЕ ЗАВЕРШЕНО',
    'MAINMENU_COMMUNITY': 'СПІЛЬНОТА',
    'MAINMENU_COOP_OPTION': 'КООПЕРАТИВНА КАМПАНІЯ',
    'MAINMENU_DLC': 'ЗАВАНТАЖУВАНИЙ КОНТЕНТ',
    'MAINMENU_MACHINIMA_MODE': 'РЕДАКТОР КІНОРОЛИКІВ',
    'MAIN_MENU_ACCOUNT_PICKER': 'ЗМІНИТИ ПРОФІЛЬ',
    'PLATFORM_XBOX_COMMUNITY_AGE_RESTRICTED': 'Функції спільноти недоступні через вікові обмеження.',
    'PLT_QUIT_GAME': 'ВИЙТИ З ГРИ',
    'PLT_QUIT_GAME_WARNING': 'Ви впевнені, що хочете вийти з гри?',
    'MULTI_NOT_SIGNED_IN_PS3': 'Щоб скористатися цією функцією, увійдіть у профіль.',
    'MENU_PC_SIGN_IN_ERROR': 'Щоб користуватися мережевими функціями, потрібне підключення до Інтернету, а Steam не має бути в автономному режимі.',
    'MENU_PC_SIGN_IN_ERROR_EPIC': 'Щоб користуватися мережевими функціями, увійдіть в акаунт Epic.',
    'MENU_XBOX_PARTY_JOIN': 'ПРИЄДНАТИСЯ ДО ГРИ ГРУПИ',
    'ADD_BOOKMARK': 'ДОДАТИ ЗАКЛАДКУ',
    'CELL_TAXI_CAB': 'ТАКСІ',
    'MAP_CITY_NAME': 'СТІЛПОРТ',
    'MENU_GPS': 'GPS',
    'MENU_REMOVE_GPS': 'ПРИБРАТИ GPS',
    'MENU_RESUME_GAME': 'ПРОДОВЖИТИ ГРУ',
    'MENU_SET_GPS': 'ПРОКЛАСТИ GPS',
    'PAUSE_MAP_EXIT_CRIB': 'ВИЙТИ З ПЕРЕХОДУ',
    'PAUSE_MAP_STAG_POPUP_BODY': "Зараз вам належить {0}%%% цього району. Захоплення району завершить решту занять, бандитські операції та дозволить викупити всі об'єкти. Ви впевнені?",
    'PAUSE_MAP_STAG_POPUP_BODY_CLIENT': "Зараз вам належить {0}%%% цього району. Захоплення району завершить решту занять, бандитські операції та дозволить викупити всі об'єкти. Ви впевнені?\n\nПримітка: зміни на карті міста стануть видимі наступного разу, коли ви гратимете в одиночній грі або як хост у кооперативі.",
    'PAUSE_MAP_STAG_POPUP_TITLE': 'ЗАХОПЛЕННЯ РАЙОНУ',
    'PAUSE_MAP_STAG_TAKEOVER_HINT': 'ЗАХОПИТИ РАЙОН',
    'PAUSE_MENU_ACCEPT': 'ПРИЙНЯТИ',
    'REMOVE_BOOKMARK': 'ПРИБРАТИ ЗАКЛАДКУ',
    'MENU_AUDIO_INTERACTIVE_MUSIC': 'ІНТЕРАКТИВНА МУЗИКА',
    'MENU_AUDIO_LICENSED_MUSIC': 'ВИМКНУТИ ЛІЦЕНЗІЙНУ МУЗИКУ',
    'MENU_AUDIO_MUSIC': 'МУЗИКА',
    'MENU_AUDIO_OVERALL': 'ЗАГАЛЬНА ГУЧНІСТЬ',
    'MENU_AUDIO_RADIO': 'РАДІО В АВТО',
    'MENU_AUDIO_SFX': 'ЕФЕКТИ',
    'MENU_AUDIO_VOICE': 'ГОЛОС',
    'MENU_CONTROLS_SUBTITLES': 'ПОКАЗУВАТИ СУБТИТРИ',
    'MENU_OPTIONS_AUDIO': 'ЗВУК',
    'OPTION_NO': 'НІ',
    'OPTION_YES': 'ТАК',
    'PLT_MENU_AUDIO_VOICE_ENABLE': 'ГОЛОСОВИЙ ЧАТ',
    'PLT_MENU_SETUP_MIC': 'НАЛАШТУВАТИ МІКРОФОН',
    'PLT_MENU_VOICE_ALWAYS_ON': 'ЗАВЖДИ УВІМКНЕНИЙ',
    'PLT_MENU_VOICE_DISABLED': 'ВИМКНЕНО',
    'PLT_MENU_VOICE_PUSH_TO_TALK': 'РОЗМОВА ЗА КНОПКОЮ',
    'RADIO_ALWAYS_ON': 'ЗАВЖДИ',
    'RADIO_HIJACK_ON': 'ПЕРЕХОПЛЕННЯ',
    'RADIO_LIFE_LIKE': 'ВРУЧНУ',
    'MENU_OPTIONS_CLIP_SELECT': 'КІНОРОЛИКИ',
    'PC_CA_CANCEL': 'СКАСУВАТИ',
    'PC_CA_CLONE': 'СТВОРИТИ КОПІЮ',
    'PC_CA_DELETE': 'ВИДАЛИТИ',
    'PC_CA_EDIT_EXPORT': 'ЗАВАНТАЖИТИ Й РЕДАГУВАТИ',
    'PC_CLIP_ACTIONS': 'ВИБЕРІТЬ ДІЮ ДЛЯ ЦЬОГО КЛІПУ',
    'PC_CLIP_DELETE_CONFIRM': 'Ви впевнені, що хочете видалити цей кліп? Цю дію не можна скасувати.',
    'SAVE_CLIP': 'Зберегти кінематографічний кліп',
    'SAVE_CLIP_NAME': 'Введіть назву для цього кліпу',
    'CONTROLS_CROUCH_TOGGLE': 'ПЕРЕМИКАЧ ПРИСІДАННЯ',
    'CONTROLS_FINE_AUTO_AIM': 'ЗАХОПЛЕННЯ ЦІЛЕЙ',
    'CONTROLS_FORCE_FEED': 'ВІБРАЦІЯ',
    'CONTROLS_INVERT_AIRCRAFT_PITCH': 'ІНВЕРТУВАТИ ЛІТАК ВГОРУ/ВНИЗ',
    'CONTROLS_SENSE_H': 'ЧУТЛИВІСТЬ ПРИЦІЛЮВАННЯ ЛІВОРУЧ/ПРАВОРУЧ',
    'CONTROLS_SENSE_V': 'ЧУТЛИВІСТЬ ПРИЦІЛЮВАННЯ ВГОРУ/ВНИЗ',
    'CONTROLS_TITLE': 'КЕРУВАННЯ',
    'MENU_ADVANCED': 'РОЗШИРЕНЕ',
    'MENU_AIRPLANE_CONTROLS': 'КЕРУВАННЯ ЛІТАКОМ',
    'MENU_CONTROLLER_OPTIONS_TITLE': 'ГЕЙМПАД',
    'MENU_CONTROLS_INVERT_ROTATION': 'ІНВЕРТУВАТИ ПРИЦІЛЮВАННЯ ЛІВОРУЧ/ПРАВОРУЧ',
    'MENU_CONTROLS_INVERT_Y': 'ІНВЕРТУВАТИ ПРИЦІЛЮВАННЯ ВГОРУ/ВНИЗ',
    'MENU_CONTROL_SCHEMES': 'СХЕМИ КЕРУВАННЯ',
    'MENU_DELAYED': 'ІЗ ЗАТРИМКОЮ',
    'MENU_INSTANT': 'МИТТЄВО',
    'MENU_NORMAL': 'НОРМАЛЬНО',
    'MENU_VEHICLE_CAMERA_SNAP': 'ФІКСАЦІЯ КАМЕРИ В АВТО',
    'CONTROLS_MINIMAP_VIEW': 'ВИГЛЯД МІНІКАРТИ',
    'MENU_AIRPLANE_HANDLING': 'ПОВЕДІНКА ЛІТАКА',
    'MENU_DIFFICULTY': 'СКЛАДНІСТЬ',
    'MENU_GAMEPLAY': 'ГЕЙМПЛЕЙ',
    'MENU_OPTIONS_GAMEPLAY_AIRPLANE_TIP': 'НОРМАЛЬНА: ЛЕГКО ОСВОЇТИ; РОЗШИРЕНА: АВІАСИМУЛЯТОР',
    'MENU_OPTIONS_GAMEPLAY_DIFFICULTY_TIP': 'СКЛАДНІСТЬ ГРИ',
    'MENU_OPTIONS_GAMEPLAY_FOCUS_TIP': 'АВТОПАУЗА, КОЛИ ВІКНО ГРИ ВТРАЧАЄ ФОКУС',
    'MENU_OPTIONS_GAMEPLAY_MINIMAP_TIP': 'ЧИ ОБЕРТАЄТЬСЯ МІНІКАРТА ЗА КАМЕРОЮ',
    'MENU_OPTIONS_GAMEPLAY_RADIO_TIP': 'ЧИ ВМИКАЄТЬСЯ РАДІО ПРИ СІДАННІ В АВТО',
    'MENU_OPTIONS_GAMEPLAY_SUBTITLES_TIP': 'УВІМКНУТИ АБО ВИМКНУТИ СУБТИТРИ',
    'MENU_OPTION_SHOW_FILM_GRAIN': 'ЗЕРНИСТІСТЬ ПЛІВКИ',
    'MINIMAP_ROTATIONAL': 'ОБЕРТАЛЬНА',
    'MINIMAP_STATIC': 'СТАТИЧНА',
    'PLT_MENU_PAUSE_FOCUS': 'ПАУЗА ПРИ ВТРАТІ ФОКУСУ',
    'MENU_DISPLAY_MONITOR_ADJUSTMENT': 'ПАРАМЕТРИ ДИСПЛЕЯ',
    'MENU_DISPLAY_TITLE': 'ДИСПЛЕЙ',
    'MENU_VSYNC_CUTSCENE_TEXT': 'V-SYNC (РОЛИКИ)',
    'MENU_VSYNC_GAMEPLAY_TEXT': 'V-SYNC (ГЕЙМПЛЕЙ)',
    'MENU_BRIGHTNESS_CALIBRATION_DESCRIPTION': 'Налаштуйте яскравість так, щоб центральна фігура ледь була видна.',
    'MENU_BRIGHTNESS_CALIBRATION_DESCRIPTION_ONE_TIME': 'Налаштуйте яскравість так, щоб центральна фігура ледь була видна. Ви можете змінити це налаштування будь-коли в меню «Налаштування».',
    'MENU_DISPLAY_BRIGHTNESS': 'ЯСКРАВІСТЬ',
    'MENU_DISPLAY_CALIBRATION_DESCRIPTION': 'Налаштуйте гаму на свій смак.',
    'MENU_DISPLAY_CALIBRATION_DESCRIPTION_ONE_TIME': 'Налаштуйте гаму на свій смак. Ви можете змінити це налаштування будь-коли в меню «Налаштування».',
    'MENU_OPTIONS_GAMMA': 'ГАМА',
    'MENU_CHANGES_MADE_BODY': 'Зміни зроблено. Застосувати поточні зміни?',
    'MENU_CHANGES_MADE_TITLE': 'ЗАСТОСУВАТИ ЗМІНИ?',
    'MENU_CUSTOM': 'ВЛАСНІ',
    'MENU_DISCARD': 'СКАСУВАТИ',
    'MENU_HIGH': 'ВИСОКА',
    'MENU_LOW': 'НИЗЬКА',
    'MENU_MEDIUM': 'СЕРЕДНЯ',
    'MENU_OFF': 'ВИМКНЕНО',
    'MENU_ULTRA': 'УЛЬТРА',
    'OPTIONS_MENU_AUTO_DETECT_DESC': 'Це замінить ваші налаштування типовими й вибере профіль продуктивності на основі вашої відеокарти. Ви впевнені?',
    'PLT_ANISOTROPIC_EIGHT': 'АНІЗОТРОПНА 8X',
    'PLT_ANISOTROPIC_FOUR': 'АНІЗОТРОПНА 4X',
    'PLT_ANISOTROPIC_SIXTEEN': 'АНІЗОТРОПНА 16X',
    'PLT_ANISOTROPIC_TWO': 'АНІЗОТРОПНА 2X',
    'PLT_MENU_AMBIENT_OCCLUSION': 'ЗАТІНЕННЯ ВІД ОТОЧЕННЯ',
    'PLT_MENU_AMBIENT_OCCLUSION_TOOLTIP': 'ОДИН КАДР АБО НАКОПИЧУВАЛЬНЕ',
    'PLT_MENU_ANTI_ALIASING': 'ЗГЛАДЖУВАННЯ',
    'PLT_MENU_ANTI_ALIASING_TOOLTIP': 'ЗГЛАДЖУЄ НЕРІВНІ КРАЇ',
    'PLT_MENU_APPLY': 'ЗАСТОСУВАТИ',
    'PLT_MENU_ASPECT': 'СПІВВІДНОШЕННЯ СТОРІН',
    'PLT_MENU_ASPECT_TOOLTIP': 'СПІВВІДНОШЕННЯ СТОРІН МОЖНА ЗМІНИТИ ЛИШЕ НА ГОЛОВНОМУ ЕКРАНІ',
    'PLT_MENU_AUTO_DETECT': 'АВТОВИЗНАЧЕННЯ',
    'PLT_MENU_BRIGHTNESS_TOOLTIP': 'ВІДКРИТИ МЕНЮ ЯСКРАВОСТІ ЕКРАНА',
    'PLT_MENU_DISPLAY_INDEX': 'МОНІТОР',
    'PLT_MENU_DISPLAY_INDEX_TOOLTIP': 'ЯКИЙ МОНІТОР ВИКОРИСТОВУВАТИ НА ПОВНИЙ ЕКРАН',
    'PLT_MENU_DISPLAY_MODE': 'РЕЖИМ ДИСПЛЕЯ',
    'PLT_MENU_DISPLAY_MODE_TOOLTIP': 'ПОВНИЙ ЕКРАН АБО ВІКНО',
    'PLT_MENU_DISPLAY_OPTIONS_CONFIRM': 'ПРИЙНЯТИ НАЛАШТУВАННЯ?',
    'PLT_MENU_DISPLAY_OPTIONS_CONFIRM_TEXT': 'Бажаєте зберегти ці налаштування?\nЇх буде автоматично повернуто через 15 секунд.',
    'PLT_MENU_DISPLAY_PRESET': 'ПРОФІЛЬ',
    'PLT_MENU_DISPLAY_PRESET_TOOLTIP': 'ВИБЕРІТЬ РІВЕНЬ ПРОДУКТИВНОСТІ ВАШОГО ПК',
    'PLT_MENU_FULL_SCREEN': 'ПОВНИЙ ЕКРАН',
    'PLT_MENU_HIGH_DX10_ONLY': 'ВИСОКА (DX10 АБО ВИЩЕ)',
    'PLT_MENU_LIGHTING_DETAIL': 'ДЕТАЛІЗАЦІЯ ОСВІТЛЕННЯ',
    'PLT_MENU_LIGHTING_DETAIL_TOOLTIP': 'РОЗДІЛЬНА ЗДАТНІСТЬ ОСВІТЛЕННЯ',
    'PLT_MENU_MED_DX10_ONLY': 'СЕРЕДНЯ (DX10 АБО ВИЩЕ)',
    'PLT_MENU_POST_PROCESSING_DETAIL': 'ДЕТАЛІЗАЦІЯ ПОСТОБРОБКИ',
    'PLT_MENU_POST_PROCESSING_DETAIL_TOOLTIP': 'HDR, РОЗМИВ РУХУ Й ГЛИБИНА РІЗКОСТІ',
    'PLT_MENU_REFLECTIONS': 'ВІДБИТТЯ',
    'PLT_MENU_REFLECTIONS_TOOLTIP': 'ВМИКАЄ ЗВИЧАЙНІ ВІДБИТТЯ АБО ВІДБИТТЯ ГЕОМЕТРИЧНИХ ШЕЙДЕРІВ',
    'PLT_MENU_RESOLUTIONS': 'РОЗДІЛЬНА ЗДАТНІСТЬ',
    'PLT_MENU_RESOLUTIONS_TOOLTIP': 'ВИБЕРІТЬ БАЖАНУ РОЗДІЛЬНУ ЗДАТНІСТЬ',
    'PLT_MENU_SCENE_DETAIL': 'ДЕТАЛІЗАЦІЯ СЦЕН',
    'PLT_MENU_SCENE_DETAIL_TOOLTIP': "КЕРУЄ КІЛЬКІСТЮ Й ДЕТАЛІЗАЦІЄЮ ОБ'ЄКТІВ СЦЕНИ",
    'PLT_MENU_SHADOW_DETAIL': 'ДЕТАЛІЗАЦІЯ ТІНЕЙ',
    'PLT_MENU_SHADOW_DETAIL_TOOLTIP': 'РОЗДІЛЬНА ЗДАТНІСТЬ КАРТ ТІНЕЙ',
    'PLT_MENU_STANDARD': 'СТАНДАРТНА',
    'PLT_MENU_TEXTURE_FILTER_MODE': 'РЕЖИМ ФІЛЬТРАЦІЇ',
    'PLT_MENU_TEXTURE_FILTER_MODE_TOOLTIP': 'ВИЩЕ — КРАЩЕ, АЛЕ ПОВІЛЬНІШЕ',
    'PLT_MENU_VSYNC': 'VSYNC',
    'PLT_MENU_VSYNC_TOOLTIP': 'ВЕРТИКАЛЬНА СИНХРОНІЗАЦІЯ ДЛЯ УСУНЕННЯ РОЗРИВІВ НА ПОВНОМУ ЕКРАНІ',
    'PLT_MENU_WIDESCREEN': 'ШИРОКОЕКРАННИЙ',
    'PLT_MENU_WINDOWED': 'У ВІКНІ',
    'PLT_TRILINEAR': 'ТРИЛІНІЙНА',
    'MENU_CONTROL_OPTIONS': 'ПАРАМЕТРИ КЕРУВАННЯ',
    'MENU_OPTIONS_DISPLAY': 'ДИСПЛЕЙ',
    'MENU_OPTIONS_MOUSE': 'КЕРУВАННЯ',
    'MENU_OPTIONS_TITLE': 'НАЛАШТУВАННЯ',
    'MENU_CAMERA_SMART': 'РОЗУМНА',
    'MENU_CONTROLLER_OPTIONS': 'ПАРАМЕТРИ ГЕЙМПАДА',
    'MENU_MOUSE_CONTROLS_HORIZ_SENS': 'ЧУТЛИВІСТЬ МИШІ ЛІВОРУЧ/ПРАВОРУЧ',
    'MENU_MOUSE_CONTROLS_INVERT_X': 'ІНВЕРТУВАТИ ПРИЦІЛЮВАННЯ МИШЕЮ ЛІВОРУЧ/ПРАВОРУЧ',
    'MENU_MOUSE_CONTROLS_INVERT_Y': 'ІНВЕРТУВАТИ ПРИЦІЛЮВАННЯ МИШЕЮ ВГОРУ/ВНИЗ',
    'MENU_MOUSE_CONTROLS_VERT_SENS': 'ЧУТЛИВІСТЬ МИШІ ВГОРУ/ВНИЗ',
    'MENU_OPTIONS_REMAP': 'ПРИЗНАЧИТИ КЛАВІШІ Й КНОПКИ',
    'MOUSE_TITLE': 'КЕРУВАННЯ',
    'MENU_CATEGORY': 'КАТЕГОРІЯ',
    'MENU_CATEGORY_CAR': 'АВТО / МОТОЦИКЛ',
    'MENU_CATEGORY_GENERAL': 'ЗАГАЛЬНЕ',
    'MENU_CATEGORY_HELI': 'ГЕЛІКОПТЕР',
    'MENU_CATEGORY_ONFOOT': 'ПІШКИ',
    'MENU_CATEGORY_PLANE': 'ЛІТАК',
    'MENU_CATEGORY_TANK': 'ТАНК',
    'MENU_PRIMARY_ASSIGNMENT': 'ОСНОВНЕ ПРИЗНАЧЕННЯ КНОПКИ',
    'MENU_RESTORE_ALL_DEFAULTS': 'СКИНУТИ ТИПОВІ ДЛЯ ВСІХ КАТЕГОРІЙ',
    'MENU_SECONDARY_ASSIGNMENT': 'АЛЬТЕРНАТИВНЕ ПРИЗНАЧЕННЯ КНОПКИ',
    'COOP_LOAD_OLD_TEXT': 'ЗАВАНТАЖИТИ',
    'HUD_WAIT_FOR_PARTNER_TO_JOIN': 'Потрібно зачекати, поки партнер завершить приєднання.',
    'MENU_DELETE_SAVE': 'Ви впевнені, що хочете видалити це збереження?',
    'MENU_OPTIONS_DELETE': 'ВИДАЛИТИ',
    'MENU_OPTIONS_SELECT_STORAGE': 'ВИБРАТИ НОСІЙ',
    'SAVELOAD_LOAD_GAME_CONFIRM_EXPOSITION': 'Ви втратите весь незбережений прогрес, якщо завантажите збереження.\nПродовжити?',
    'SAVELOAD_NEW_SAVE_GAME': 'НОВЕ ЗБЕРЕЖЕННЯ',
    'SAVELOAD_NOTHING_TO_LOAD': 'НЕМАЄ ЗБЕРЕЖЕНЬ',
    'TRIGGER_SAVE': 'ЗБЕРЕГТИ',
    'HORDE_MODE_MENU_EXIT': 'ВИЙТИ В ГОЛОВНЕ МЕНЮ',
    'HUD_CANCEL_ACTIVITY': 'ПОВТОРИТИ АБО ВИЙТИ ІЗ ЗАНЯТТЯ',
    'HUD_CANCEL_DIVERSION': 'ВИЙТИ З ДИВЕРСІЇ',
    'HUD_CANCEL_MISSION': 'ПОВТОРИТИ АБО ВИЙТИ З МІСІЇ',
    'MENU_GAME_PAUSED': 'ГРА НА ПАУЗІ',
    'PAUSE_MENU_HELP': 'ЦИФРОВИЙ ПОСІБНИК',
    'PAUSE_VOICE_TUT': 'ГОЛОСОВІ КОМАНДИ',
    'SAVELOAD_ACTIVITY_WARNING': 'Прогрес заняття не зберігається. Якщо завантажити це збереження, прогрес буде відновлено до початку цього заняття.',
    'SAVELOAD_CANT_ENTER_AUTOSAVE': 'Це меню недоступне під час автоматичного збереження. Спробуйте ще раз, коли автозбереження завершиться.',
    'SAVELOAD_CANT_ENTER_JOINING': 'Це меню недоступне, поки партнер приєднується до гри. Спробуйте ще раз, коли партнер завершить приєднання.',
    'SAVELOAD_MISSION_WARNING': 'Контрольні точки місії не зберігаються. Якщо завантажити це збереження, прогрес буде відновлено до початку місії.',
    # --- r130: loading / saving / autosave / notice tags (loading.tsv, 54) ---
    'AUTOSAVING': 'Збереження...',
    'COMMUNITY_LOADING': "ЗВ'ЯЗОК ІЗ САЙТОМ СПІЛЬНОТИ...",
    'CONTINUE_WITHOUT_SAVING': 'ПРОДОВЖИТИ БЕЗ ЗБЕРЕЖЕННЯ',
    'COOP_SERVER_SAVEGAME_LOADING': '%ls завантажує збережену гру.\nЗберегти ваш прогрес перед повторним приєднанням?',
    'DLC_STORE_LOADING': 'Отримання завантажуваного контенту',
    'MENU_WEAPON_RELOADING': 'ПЕРЕЗАРЯДЖЕННЯ',
    'MM_LOAD_LOADING': 'ЗАВАНТАЖЕННЯ',
    'SAVELOAD_AUTOSAVE_DEVICE_FULL': 'На поточному носії недостатньо місця. Щоб виконати автозбереження, потрібно вибрати інший носій.\nВибрати інший носій зараз?',
    'SAVELOAD_AUTOSAVE_DEVICE_FULL_ERROR': 'Ваш жорсткий диск заповнено. Не вдалося виконати автозбереження.',
    'SAVELOAD_AUTOSAVE_NO_DEVICE': 'Носій не вибрано. Щоб виконати автозбереження, потрібно вибрати носій.\nВибрати носій зараз?',
    'SAVELOAD_AUTOSAVE_OVERWRITE': 'Є автоматичне збереження. Якщо продовжити, наявне автоматичне збереження буде перезаписано. Продовжити?',
    'SAVELOAD_BAD_VERSION': 'Недійсна версія збереження',
    'SAVELOAD_CHECK_FREE_SPACE': 'На системному носії недостатньо місця\nдля основного збереження гри та профілю користувача.\nПоверніться до меню XMB (XrossMediaBar), щоб\nзвільнити приблизно %iKB.',
    'SAVELOAD_DEVICE_UNAVAILABLE': 'НОСІЙ НЕДОСТУПНИЙ',
    'SAVELOAD_DEVICE_UNAVAILABLE_OPEN_DEVICE_SELECTOR': 'ВИБРАТИ ІНШИЙ НОСІЙ',
    'SAVELOAD_ERROR': 'ПОПЕРЕДЖЕННЯ',
    'SAVELOAD_HDR_CHEATS': 'ЧИТИ УВІМКНЕНО',
    'SAVELOAD_HDR_CHEATS_ENABLED': 'Чити увімкнено',
    'SAVELOAD_HDR_DIFFICULTY': 'СКЛАДНІСТЬ: {0}',
    'SAVELOAD_HDR_HOODS': '{0}/{1} РАЙОНІВ ЗАХОПЛЕНО',
    'SAVELOAD_HDR_MISSIONS': '{0} МІСІЙ ЗАВЕРШЕНО',
    'SAVELOAD_HDR_STATUS': '{0} ЗАВЕРШЕНО           {1}',
    'SAVELOAD_MUST_SELECT_DEVICE': 'Щоб зберігати й завантажувати, потрібно вибрати носій.',
    'SAVELOAD_MUST_SIGN_IN': 'Щоб зберігати й завантажувати, потрібно увійти в профіль.',
    'SAVELOAD_MUST_SIGN_IN_PROMPT': 'Щоб завантажити гру, потрібно увійти в профіль. Увійти зараз?',
    'SAVELOAD_NOT_ENOUGH_SLOTS_NEW': 'Недостатньо слотів для нового збереження. Щоб продовжити, можна видалити старе збереження або перезаписати його.',
    'SAVELOAD_NOT_ENOUGH_SLOTS_NEW_PS3': 'Недостатньо слотів для нового збереження. Щоб продовжити, можна видалити старе збереження або перезаписати його.',
    'SAVELOAD_NOT_ENOUGH_SPACE_AUTO_PS3': 'Недостатньо місця для автозбереження. Щоб зберегти нову гру, потрібно %d КБ вільного місця. Видаліть старе збереження або продовжте без збереження.',
    'SAVELOAD_NOT_ENOUGH_SPACE_NEW': 'Недостатньо місця для нового збереження. Можна перезаписати старе збереження або вибрати інший носій.',
    'SAVELOAD_NOT_ENOUGH_SPACE_NEW_PS3': 'Недостатньо місця для нового збереження. Щоб зберегти нову гру, потрібно %d КБ вільного місця. Можна перезаписати або видалити старе збереження.',
    'SAVELOAD_NO_DEVICE': 'Щоб зберегти або завантажити гру, потрібно вибрати носій. Вибрати носій?',
    'SAVELOAD_NO_MISSIONS': 'ПРОЛОГ НЕ ЗАВЕРШЕНО',
    'SAVELOAD_NO_PROFILE_FOUND': 'ПРОФІЛЬ НЕ ВИЯВЛЕНО',
    'SAVELOAD_OVERWRITE': 'ПЕРЕЗАПИСАТИ',
    'SAVELOAD_PRIMARY_SAVE_DEVICE_PULLED': 'Носій не вибрано. Ви не зможете зберігати або завантажувати прогрес. Вибрати носій зараз?',
    'SAVELOAD_PROFILE_SUBTITLE': 'ПРОФІЛЬ',
    'SAVELOAD_SAVEFILE_CORRUPT_TITLE': 'ПОШКОДЖЕНЕ ЗБЕРЕЖЕННЯ',
    'SAVELOAD_SAVE_FAILED': 'НЕ ВДАЛОСЯ ЗБЕРЕГТИ',
    'SAVELOAD_SAVE_GAME_CONFIRM_EXPOSITION': 'Ви впевнені, що хочете перезаписати це збереження?\nУвесь попередній прогрес збереження буде перезаписано.',
    'SAVELOAD_SAVE_GAME_TITLE': 'ЗБЕРЕГТИ ГРУ',
    'SAVELOAD_SAVING_MESSAGE_TITLE': 'ЗБЕРЕЖЕННЯ',
    'SAVELOAD_SIGN_IN': 'УВІЙТИ',
    'SAVE_WARNING_GAME': 'ЗБЕРЕЖЕННЯ...',
    'SAVE_WARNING_LEGAL': 'Saints Row® IV — це гра, а не реальність. Усі персонажі, місця та події в цій грі є цілком вигаданими. Гра також містить неприйнятні висловлювання та змодельовані акти насильства, тому, ймовірно, не варто грати в неї тим, хто ставиться до себе надто серйозно.',
    'TUT_VC_IN_GAME_LOAD': 'Завантажити раніше збережену гру в меню паузи',
    'SAVELOAD_FILE_NOT_OWNED': 'U',
    'SIGN_IN_AUTOSAVE_PROMPT': 'T',
    'SAVELOAD_SAVE_DEVICE_UNAVAILABLE_FULL': 'Не вдалося зберегти, оскільки типовий\nносій більше недоступний.',
    'SAVELOAD_SAVE_GAME_DEVICE_FULL_EXPOSITION': 'На жорсткому диску недостатньо вільного місця, щоб завершити збереження.',
    'SAVELOAD_SAVING_MESSAGE_EXPOSITION': 'Зберігаємо дані. Зачекайте.',
    'SAVE_WARNING_BOOT': 'У цій грі є функція автозбереження. Коли на екрані показано цей індикатор, гра зберігається до слота автозбереження.',
    'CONTROL_QUIT_WITHOUT_SAVING': 'ВИЙТИ БЕЗ ЗБЕРЕЖЕННЯ',
    'SAVELOAD_AUTOSAVE_LABEL': 'АВТОЗБЕРЕЖЕННЯ',
    'SAVELOAD_FILE_NOT_LOADABLE': 'Не вдалося завантажити це збереження, оскільки файл пошкоджено або він недійсний.',
    # --- r130: native dialog tags (dialog_autosave.tsv + missing_dialog_us.out.txt) ---
    'MENU_TITLE_CONFIRM': 'ПІДТВЕРДИТИ',
    'START_GAME_OUT_OF_SAVE_SLOTS': 'Немає вільних слотів для збереження гри. Продовжити без збереження?',
    'START_GAME_OUT_OF_STORAGE_SPACE': 'На вибраному носії недостатньо місця для нового збереження. Вибрати інший носій або іншу гру для перезапису?',
    'CELL_PHONE_MUST_ADD_VEHICLES': 'У вашому віртуальному гаражі немає транспортних засобів. Перебуваючи в транспорті, відскануйте його за допомогою {SCAN_IMG}, щоб зберегти у віртуальному гаражі.',
    'CELL_PHONE_NO_VEHICLES': 'НЕМАЄ ТРАНСПОРТУ',
    'CELL_VEHICLE_DIALOG_NO_CASH_BODY': 'У вас недостатньо кешу, щоб відремонтувати й забрати цей транспорт.',
    'CELL_VEHICLE_DIALOG_NO_CASH_HEADER': 'НЕДОСТАТНЬО КЕШУ',
    'CELL_VEHICLE_DIALOG_REPAIRS_HEADER': 'Відремонтувати й забрати транспорт?',
    'DLC_STORE_DOWNLOAD_INSTALLED_CONFIRM': 'Цей завантажуваний контент уже встановлено й доступно. Продовжити завантаження?',
    'DLC_STORE_PURCHASE_INSTALLED_CONFIRM': 'Цей завантажуваний контент уже встановлено й доступно. Продовжити покупку?',
    'DLC_STORE_SEASON_PASS_PREREQ_CONFIRM': 'Цей завантажуваний контент буде недоступний, доки не встановлено сезонний абонемент. Продовжити завантаження?',
    'GALLERY_LOAD_SUCCESS': 'ЗАВАНТАЖЕННЯ УСПІШНЕ',
    'GALLERY_SAVE_SUCCESS': 'ЗБЕРЕЖЕННЯ УСПІШНЕ',
    'MENU_CHARACTER_OVERWRITE_CONFIRM': 'Перезаписати цього персонажа?',
    'MENU_CHARACTER_UPLOAD_CONFIRM': 'Ви впевнені, що хочете вивантажити свого персонажа?',
    'MENU_OBJ_HOMIE_LOCKED_BODY': 'Поплічник для цієї цілі зараз недоступний. Спробуйте пізніше.',
    'MENU_OBJ_HOST_LOCK_BODY': 'Хост ще не просунувся достатньо, щоб відкрити цю ціль.',
    'PC_RECORD_MODE_ERROR_NO_CODEC': 'Відеокодек, потрібний для цього режиму, зараз відсутній. Див. readme, щоб дізнатися, як його встановити.',
    'POWERS_TUT_FINAL': 'Надалі повертайтеся до меню здібностей, щоб покращувати здібності та споряджати нові елементи.',
    'QUEST_NEW_OBJECTIVE_DENY': 'Зараз ви не можете почати нову ціль завдання. Завершіть поточний ігровий процес і спробуйте ще раз.',
    'STORE_NO_ITEMS_IN_CATEGORY': 'У ЦІЙ КАТЕГОРІЇ НЕМАЄ ДОСТУПНИХ ТОВАРІВ',
    # --- r130: news ticker tags (ticker.tsv, 31 non-empty) ---
    'NEWSTICKER_LOCAL_MOTD_01': 'Ласкаво просимо до Saints Row IV: Re-Elected.',
    'NEWSTICKER_LOCAL_MOTD_03': 'Інвестуйте в покращення бонусного кешу й бонусного досвіду якомога раніше, щоб максимізувати заробіток.',
    'NEWSTICKER_LOCAL_MOTD_04': 'SaintsRow.com — місце, де є все про Saints Row.',
    'NEWSTICKER_LOCAL_MOTD_05': 'Спробуйте комбінувати здібності!',
    'NEWSTICKER_LOCAL_MOTD_06': "Використайте «Вогняне підсилення», а потім «Кам'яний тупіт» — полум'яна комбінація!",
    'NEWSTICKER_LOCAL_MOTD_07': 'Бракує кешу? Відкрийте меню кешу, щоб отримати кеш, зароблений із часом.',
    'NEWSTICKER_LOCAL_MOTD_08': 'Використовуйте здібності, щоб зняти щит Вартового.',
    'NEWSTICKER_LOCAL_MOTD_09': 'Спіймайте MASTER C.I.D., щоб скинути розшук і заробити бонусний кеш і досвід.',
    'NEWSTICKER_LOCAL_MOTD_10': 'Saints Row IV: Re-Elected: від наркопритону до пентхауса, а далі — до Білого дому.',
    'NEWSTICKER_STORE_01': 'Суперечливий закон «Жодна стриптизерка не залишиться осторонь» пройшов Сенат 62 голосами проти 31.',
    'NEWSTICKER_STORE_02': 'Спіноф «Хочу потусити з Пірсом» (відгалуження шоу «Хочу переспати з Шонді») скасовано через брак учасників.',
    'NEWSTICKER_STORE_03': 'Фільму «Святі 1600-го» пророкують рекорди касових зборів: виконавця головної ролі Джоша Бірка заздалегідь висунуто на кілька нагород.',
    'NEWSTICKER_STORE_04': '29 вересня оголошено Національним днем Saints Flow.',
    'NEWSTICKER_STORE_05': 'Протести затримують будівництво меморіалу Джонні Гета.',
    'NEWSTICKER_STORE_06': 'Керівників найвищого рівня Ultor названо фігурантами скандалу зі змови щодо цін.',
    'NEWSTICKER_STORE_07': 'Рейтинг схвалення президента впав до історичного мінімуму після останньої публічної появи.',
    'NEWSTICKER_STORE_08': 'Астрономи попереджають про неминучу катастрофу: «Ми не знаємо, що це, але щось точно насувається», — ідеться у звіті.',
    'NEWSTICKER_STORE_09': "Оголошено другий пам'ятний бокс-сет Аїші — «Bounce Like My Checks (Dubstep Remix)» вийде наступного вівторка.",
    'NEWSTICKER_STORE_10': "Колишня кандидатка в президенти Моніка Г'юз підписала семизначний видавничий контракт на відверту автобіографію.",
    'NEWSTICKER_STORE_11': 'Стілвот, батьківщина президента, визнано найкращим туристичним напрямком за версією The Sabbatical Channel.',
    'NEWSTICKER_STORE_12': 'STAG офіційно розпущено; колишні члени тепер стежать за паркуванням.',
    'NEWSTICKER_STORE_13': 'Секретна служба пройде спеціальну антибандитську підготовку. «З огляду на те л**но, з яким ми зіткнулися, ми маємо бути готові до всього», — каже директорка Шонді.',
    'NEWSTICKER_STORE_14': 'Спалах нападів свійських котів спричинив загальнонаціональне відкликання корму для котів марки Genki-Chow.',
    'NEWSTICKER_STORE_15': 'Виробник автотюнених голосових апаратів для стоми звітує про рекордні прибутки.',
    'NEWSTICKER_STORE_16': 'Історія життя колишнього професійного реслера Анхеля де ла Муерте вийде на Бродвеї. Мюзикл PILEDRIVER THE MUSICAL стартує наступного сезону.',
    'NEWSTICKER_STORE_17': 'Петиція фанатів про екранізацію культового серіалу NYTE BLAYDE набирає обертів. «Ми дуже сподіваємося, що це побачить світло дня, на відміну від головного героя, який мусить назавжди залишатися в темряві», — каже засновник петиції R4gn0r0k.',
    'NEWSTICKER_STORE_18': 'Віолу ДеВінтер призначено очільницею Федеральної резервної системи.',
    'NEWSTICKER_STORE_19': 'Медоїд приєднався до переліку національних тварин Сполучених Штатів.',
    'NEWSTICKER_STORE_20': 'FDA спантеличена аналізом інгредієнтів Saints Flow. «Я не певен, чи тигрине молоко взагалі законне», — каже речник.',
    'NEWSTICKER_STORE_21': 'Зламано десять найбільших новинних сайтів. Прессекретарка Кінзі Кенсінгтон заперечує причетність.',
    'NEWSTICKER_STORE_22': "Прапори над Білим домом приспущено через закриття мережі фастфуду Freckle Bitch's по всій країні.",
    # --- r130: credits screen tags (credits.tsv, 53 non-empty CREDITS_* tags) ---
    'CREDITS_ADDITIONAL_CONTRIBUTION': 'ДОДАТКОВИЙ ВНЕСОК',
    'CREDITS_ADIA_DIGITAL_ART_CO_LTD': 'ADIA DIGITAL ART CO. LTD.',
    'CREDITS_AGORA_GAMES': 'AGORA GAMES',
    'CREDITS_APM': 'APM',
    'CREDITS_ART': 'ХУДОЖНЄ ОФОРМЛЕННЯ',
    'CREDITS_AUDIO': 'ЗВУК',
    'CREDITS_AUDIO_VIDEO_TEAM': 'КОМАНДА ЗВУКУ Й ВІДЕО',
    'CREDITS_BENELUX': 'БЕНЕЛЮКС',
    'CREDITS_BLITZ_AGENCY': 'BLITZ AGENCY',
    'CREDITS_CHARACTER_VOICE_TALENT': 'АКТОРИ ОЗВУЧЕННЯ ПЕРСОНАЖІВ',
    'CREDITS_CORE_TECHNOLOGY_GROUP': 'ГРУПА ОСНОВНИХ ТЕХНОЛОГІЙ',
    'CREDITS_DEEP_SILVER_QA_TEAM': 'DEEP SILVER QA TEAM',
    'CREDITS_DESIGN': 'ДИЗАЙН',
    'CREDITS_ENZYME_TESTING_LABS': 'ENZYME TESTING LABS',
    'CREDITS_EXTRA_SPECIAL_THANKS': 'ДОДАТКОВА ОСОБЛИВА ПОДЯКА',
    'CREDITS_FRAME_MACHINE': 'FRAME MACHINE',
    'CREDITS_FRANCE': 'ФРАНЦІЯ',
    'CREDITS_HEAVY_DUTY': 'HEAVY DUTY',
    'CREDITS_HIGH_VOLTAGE_ORIGINAL': 'HIGH VOLTAGE SOFTWARE, INC.',
    'CREDITS_INTERNATIONAL_MARKETING': 'МІЖНАРОДНИЙ МАРКЕТИНГ',
    'CREDITS_ITALY': 'ІТАЛІЯ',
    'CREDITS_MIDDLEWARE_AND_OPEN_SOURCE_CODE': 'ПРОМІЖНЕ ПЗ І ВІДКРИТИЙ КОД',
    'CREDITS_MISCELLANEOUS': 'РІЗНЕ',
    'CREDITS_MOTION_CAPTURE_PERFORMERS': 'ВИКОНАВЦІ ЗАХОПЛЕННЯ РУХУ',
    'CREDITS_NORDICS': 'ПІВНІЧНІ КРАЇНИ',
    'CREDITS_NORTH_AMERICA': 'ПІВНІЧНА АМЕРИКА',
    'CREDITS_ONESITE': 'ONESITE',
    'CREDITS_OUTSOURCING_PARTNERS': 'ПАРТНЕРИ З АУТСОРСИНГУ',
    'CREDITS_PLASTIC_WAX': 'PLASTIC WAX',
    'CREDITS_PRIMARY_TEAM': 'ОСНОВНА КОМАНДА',
    'CREDITS_PRODUCTION': 'ВИРОБНИЦТВО',
    'CREDITS_PRODUCTION_BABIES': 'PRODUCTION BABIES',
    'CREDITS_PROGRAMMING': 'ПРОГРАМУВАННЯ',
    'CREDITS_QUALITY_ASSURANCE': 'ЗАБЕЗПЕЧЕННЯ ЯКОСТІ',
    'CREDITS_QUALITY_ASSURANCE_TEAM': 'КОМАНДА ЗАБЕЗПЕЧЕННЯ ЯКОСТІ',
    'CREDITS_SCRATCH_IMAGE': 'SCRATCH IMAGE',
    'CREDITS_SPAIN': 'ІСПАНІЯ',
    'CREDITS_SPECIAL_THANKS': 'ОСОБЛИВА ПОДЯКА',
    'CREDITS_STUDIO_LEADERSHIP_AND_SUPPORT': 'КЕРІВНИЦТВО СТУДІЇ ТА ПІДТРИМКА',
    'CREDITS_STUDIO_MANAGEMENT': 'УПРАВЛІННЯ СТУДІЄЮ',
    'CREDITS_TEAM_MANAGEMENT': 'УПРАВЛІННЯ КОМАНДОЮ',
    'CREDITS_TESTRONIC_LABS': 'TESTRONIC LABS',
    'CREDITS_UNITED_KINGDOM': 'ВЕЛИКА БРИТАНІЯ',
    'CREDITS_VOICE_OVER_PRODUCTION': 'ВИРОБНИЦТВО ОЗВУЧЕННЯ',
    'CREDITS_VOLTA': 'VOLTA',
    'CREDITS_WARNER_BROS_POST_PRODUCTION': 'WARNER BROS POST PRODUCTION AUDIO SERVICES',
    'CREDITS_WINKING_ENTERTAINMENT_LTD': 'WINKING ENTERTAINMENT, LTD.',
    'CREDITS_DEEP_SILVER': 'DEEP SILVER',
    'CREDITS_DEVELOPMENT_PARTNERS': 'ПАРТНЕРИ З РОЗРОБКИ',
    'CREDITS_HIGH_VOLTAGE': 'РЕМАСТЕР ВІД\n©HIGH VOLTAGE SOFTWARE, INC.',
    'CREDITS_MORE_LEGAL_STUFF': 'БІЛЬШЕ ЮРИДИЧНОЇ ІНФОРМАЦІЇ',
    'CREDITS_MUSIC': 'МУЗИКА',
    'CREDITS_VOLITION': 'VOLITION',
}

# Raw English UI text (Lua rows / bridge messages) -> Ukrainian.
UA_TEXT: dict[str, str] = {
    'AUTO': 'АВТО',
    'AUTO (GAME)': 'АВТО (ГРА)',
    'ON': 'УВІМК.',
    'OFF': 'ВИМК.',
    'SR4 FIX': 'SR4 FIX',
    'DEFAULT SUBTITLES': 'СУБТИТРИ ЗА ЗАМОВЧУВАННЯМ',
    'SKIP STARTUP LOADING': 'ПРОПУСТИТИ СТАРТОВЕ ЗАВАНТАЖЕННЯ',
    'Language: official ones load next launch; Ukrainian is live.': 'Мова: офіційні — наступний запуск; українська — одразу.',
    'Default subtitles: English in cutscenes, any language.': 'Англійські субтитри в роликах за будь-якої мови.',
    'Skip startup loading: no logos; menu sooner. Next launch.': 'Пропуск логотипів; меню швидше. Наступний запуск.',
    'UKRAINIAN': 'УКРАЇНСЬКА',
    'Choose the interface language.': 'Виберіть мову інтерфейсу.',
    'STEAM ONLINE': 'STEAM ОНЛАЙН',
    'EPIC ONLINE': 'EPIC ОНЛАЙН',
    'INVITE STEAM FRIENDS': 'ЗАПРОСИТИ ДРУЗІВ STEAM',
    'INVITE EPIC FRIENDS': 'ЗАПРОСИТИ ДРУЗІВ EPIC',
    'ONLINE MODE': 'МЕРЕЖЕВИЙ РЕЖИМ',
    'STABILITY PATCHES': 'ПАТЧІ СТАБІЛЬНОСТІ',
    'LOADING PATCHES': 'ПАТЧІ ЗАВАНТАЖЕННЯ',
    'ASYNC LOADING': 'АСИНХРОННЕ ЗАВАНТАЖЕННЯ',
    'DIAGNOSTICS': 'ДІАГНОСТИКА',
    'VERBOSE LOG': 'ДЕТАЛЬНИЙ ЖУРНАЛ',
    'LANGUAGE': 'МОВА',
    'Online mode: auto, Steam or EOS. Restart required.': 'Мережевий режим: auto, Steam чи EOS. Перезапуск.',
    'Stability patches: crashes, disconnects, loading. Saved.': 'Стабільність: збої, розриви, завантаження. Збережено.',
    'Loading patches: mods and cross-play missions. Saved.': 'Патчі завантаження: моди й крос-плей. Збережено.',
    'Async loading: experimental background missions. Saved.': 'Асинхронне завантаження: фонові місії. Збережено.',
    'Diagnostics: extra network and loading log details. Saved.': 'Діагностика: деталі мережі й завантаження. Збережено.',
    'Verbose log: detailed SR4 Fix messages in log. Saved.': 'Детальний журнал: повідомлення SR4 Fix. Збережено.',
    'Search friends...': 'Пошук друзів...',
    'No friends match your search': 'Немає друзів за запитом',
    'No friends in this filter (F1: all)': 'Немає друзів за фільтром (F1 — усі)',
    'ALL': 'УСІ',
    'STEAM': 'STEAM',
    'EPIC': 'EPIC',
    'Filter: Steam only': 'Фільтр: лише Steam',
    'Filter: Epic only': 'Фільтр: лише Epic',
    'Filter: all friends': 'Фільтр: усі друзі',
    'Steam friends list (Steam native mode).': 'Список друзів Steam (рідний режим Steam).',
    'Steam friends list (cross-play with Epic friends is available).': 'Список друзів Steam (доступний крос-плей із друзями Epic).',
    'Epic friends list (Epic Online Services, cross-play with Steam friends is available).': 'Список друзів Epic (Epic Online Services, доступний крос-плей із друзями Steam).',
    'Steam is not available. Start Steam and launch the game through Steam, or set mode=eos in sr4fix.ini to play through Epic Online Services.': 'Steam недоступний. Запустіть Steam і гру через Steam або встановіть mode=eos у sr4fix.ini, щоб грати через Epic Online Services.',
    'Epic Online Services is disabled while sr4fix.ini uses mode=steam. To play with Epic Games friends or cross-play, set mode=eos in sr4fix.ini and restart the game.': 'Epic Online Services вимкнено, поки sr4fix.ini діє mode=steam. Щоб грати з друзями з Epic чи в крос-плеї, встановіть mode=eos у sr4fix.ini і перезапустіть гру.',
    'Could not join the Steam friend. Make sure the friend is hosting a joinable co-op game and try again.': 'Не вдалося приєднатися до друга у Steam. Переконайтеся, що друг проводить гру в кооперативі й до неї можна приєднатися, і спробуйте ще раз.',
    'Could not join the Epic friend. Make sure the friend is hosting a joinable co-op game and try again.': 'Не вдалося приєднатися до друга в Epic. Переконайтеся, що друг проводить гру в кооперативі й до неї можна приєднатися, і спробуйте ще раз.',
    'Could not save the SR4 Fix setting to sr4fix.ini. Check that the game folder is writable.': 'Не вдалося зберегти налаштування SR4 Fix у sr4fix.ini. Перевірте, чи дозволено запис у теку гри.',
    'Could not save the SR4 Fix defaults to sr4fix.ini. Check that the game folder is writable.': 'Не вдалося зберегти типові налаштування SR4 Fix у sr4fix.ini. Перевірте, чи дозволено запис у теку гри.',
    # --- r130: neutral, accurate tooltips (issue 8); old tooltip keys kept above ---
    'Language: switches the game\'s native menus and text immediately.': 'Мова: одразу перемикає рідні меню та тексти гри.',
    'Language: if native menus do not change, restart the game.': 'Мова: якщо рідні меню не змінилися, перезапустіть гру.',
    'Subtitles: force English in cutscenes. Applies immediately.': 'Субтитри: завжди англійською в роликах. Діє одразу.',
    'Skip startup loading: no logos; menu sooner after a restart.': 'Пропуск стартового завантаження: без логотипів; меню швидше після перезапуску.',
}

# All-language translations for the mod's own UI strings (issue 6, r130).
# Key = exact English string (the same key as UA_TEXT, which supplies Ukrainian).
# Values are proper Unicode, authored by hand (never VF3/le_strings glyph codes).
UI_I18N_LANGS = ('fr', 'de', 'it', 'es', 'pl', 'ru', 'jp')
UI_I18N: dict[str, dict[str, str]] = {
    'AUTO': {
        'fr': 'AUTO', 'de': 'AUTO', 'it': 'AUTO', 'es': 'AUTO',
        'pl': 'AUTO', 'ru': 'АВТО', 'jp': '自動',
    },
    'AUTO (GAME)': {
        'fr': 'AUTO (JEU)', 'de': 'AUTO (SPIEL)', 'it': 'AUTO (GIOCO)', 'es': 'AUTO (JUEGO)',
        'pl': 'AUTO (GRA)', 'ru': 'АВТО (ИГРА)', 'jp': '自動 (ゲーム)',
    },
    'ON': {
        'fr': 'ACTIVÉ', 'de': 'EIN', 'it': 'ATTIVO', 'es': 'ACTIVADO',
        'pl': 'WŁ.', 'ru': 'ВКЛ.', 'jp': 'オン',
    },
    'OFF': {
        'fr': 'DÉSACTIVÉ', 'de': 'AUS', 'it': 'DISATTIVATO', 'es': 'DESACTIVADO',
        'pl': 'WYŁ.', 'ru': 'ВЫКЛ.', 'jp': 'オフ',
    },
    'SR4 FIX': {
        'fr': 'SR4 FIX', 'de': 'SR4 FIX', 'it': 'SR4 FIX', 'es': 'SR4 FIX',
        'pl': 'SR4 FIX', 'ru': 'SR4 FIX', 'jp': 'SR4 FIX',
    },
    'DEFAULT SUBTITLES': {
        'fr': 'SOUS-TITRES PAR DÉFAUT', 'de': 'STANDARD-UNTERTITEL', 'it': 'SOTTOTITOLI PREDEFINITI', 'es': 'SUBTÍTULOS PREDETERMINADOS',
        'pl': 'DOMYŚLNE NAPISY', 'ru': 'СУБТИТРЫ ПО УМОЛЧАНИЮ', 'jp': '既定の字幕',
    },
    'SKIP STARTUP LOADING': {
        'fr': 'IGNORER LE CHARGEMENT DU DÉMARRAGE', 'de': 'STARTLADEN ÜBERSPRINGEN', 'it': 'SALTA CARICAMENTO INIZIALE', 'es': 'OMITIR CARGA DE INICIO',
        'pl': 'POMIŃ ŁADOWANIE STARTOWE', 'ru': 'ПРОПУСТИТЬ СТАРТОВУЮ ЗАГРУЗКУ', 'jp': '起動時の読み込みをスキップ',
    },
    'Language: official ones load next launch; Ukrainian is live.': {
        'fr': "Langue : les langues officielles se chargent au prochain lancement ; l'ukrainien est immédiat.",
        'de': 'Sprache: Offizielle Sprachen werden beim nächsten Start geladen; Ukrainisch ist sofort aktiv.',
        'it': "Lingua: le lingue ufficiali si caricano al prossimo avvio; l'ucraino è immediato.",
        'es': 'Idioma: los idiomas oficiales se cargan en el próximo inicio; el ucraniano es inmediato.',
        'pl': 'Język: języki oficjalne wczytają się przy następnym uruchomieniu; ukraiński działa od razu.',
        'ru': 'Язык: официальные языки загрузятся при следующем запуске; украинский — сразу.',
        'jp': '言語: 公式言語は次回起動時に読み込まれます。ウクライナ語は即時反映されます。',
    },
    'Default subtitles: English in cutscenes, any language.': {
        'fr': 'Sous-titres par défaut : anglais dans les cinématiques, quelle que soit la langue.',
        'de': 'Standard-Untertitel: Englisch in Zwischensequenzen, unabhängig von der Sprache.',
        'it': 'Sottotitoli predefiniti: inglese nelle cinematiche, in qualsiasi lingua.',
        'es': 'Subtítulos predeterminados: inglés en las cinemáticas, en cualquier idioma.',
        'pl': 'Domyślne napisy: angielskie w przerywnikach, w każdym języku.',
        'ru': 'Субтитры по умолчанию: английские в роликах, для любого языка.',
        'jp': '既定の字幕: カットシーンは常に英語（全言語共通）。',
    },
    'Skip startup loading: no logos; menu sooner. Next launch.': {
        'fr': 'Ignorer le chargement du démarrage : sans logos ; menu plus rapide. Prochain lancement.',
        'de': 'Startladen überspringen: keine Logos; Menü schneller. Nächster Start.',
        'it': 'Salta caricamento iniziale: niente loghi; menu più rapido. Prossimo avvio.',
        'es': 'Omitir carga de inicio: sin logos; menú más rápido. Próximo inicio.',
        'pl': 'Pomiń ładowanie startowe: bez logo; menu szybciej. Następne uruchomienie.',
        'ru': 'Пропуск стартовой загрузки: без логотипов; меню быстрее. Следующий запуск.',
        'jp': '起動時の読み込みをスキップ: ロゴなしでメニューが早く表示されます。次回起動時。',
    },
    'UKRAINIAN': {
        'fr': 'UKRAINIEN', 'de': 'UKRAINISCH', 'it': 'UCRAINO', 'es': 'UCRANIANO',
        'pl': 'UKRAIŃSKI', 'ru': 'УКРАИНСКИЙ', 'jp': 'ウクライナ語',
    },
    'Choose the interface language.': {
        'fr': "Choisissez la langue de l'interface.", 'de': 'Wähle die Sprache der Benutzeroberfläche.',
        'it': "Scegli la lingua dell'interfaccia.", 'es': 'Elige el idioma de la interfaz.',
        'pl': 'Wybierz język interfejsu.', 'ru': 'Выберите язык интерфейса.',
        'jp': '表示言語を選択してください。',
    },
    'STEAM ONLINE': {
        'fr': 'STEAM EN LIGNE', 'de': 'STEAM ONLINE', 'it': 'STEAM ONLINE', 'es': 'STEAM EN LÍNEA',
        'pl': 'STEAM ONLINE', 'ru': 'STEAM ОНЛАЙН', 'jp': 'STEAM オンライン',
    },
    'EPIC ONLINE': {
        'fr': 'EPIC EN LIGNE', 'de': 'EPIC ONLINE', 'it': 'EPIC ONLINE', 'es': 'EPIC EN LÍNEA',
        'pl': 'EPIC ONLINE', 'ru': 'EPIC ОНЛАЙН', 'jp': 'EPIC オンライン',
    },
    'INVITE STEAM FRIENDS': {
        'fr': 'INVITER DES AMIS STEAM', 'de': 'STEAM-FREUNDE EINLADEN', 'it': 'INVITA AMICI STEAM', 'es': 'INVITAR A AMIGOS DE STEAM',
        'pl': 'ZAPROŚ ZNAJOMYCH STEAM', 'ru': 'ПРИГЛАСИТЬ ДРУЗЕЙ STEAM', 'jp': 'STEAMのフレンドを招待',
    },
    'INVITE EPIC FRIENDS': {
        'fr': 'INVITER DES AMIS EPIC', 'de': 'EPIC-FREUNDE EINLADEN', 'it': 'INVITA AMICI EPIC', 'es': 'INVITAR A AMIGOS DE EPIC',
        'pl': 'ZAPROŚ ZNAJOMYCH EPIC', 'ru': 'ПРИГЛАСИТЬ ДРУЗЕЙ EPIC', 'jp': 'EPICのフレンドを招待',
    },
    'ONLINE MODE': {
        'fr': 'MODE EN LIGNE', 'de': 'ONLINE-MODUS', 'it': 'MODALITÀ ONLINE', 'es': 'MODO EN LÍNEA',
        'pl': 'TRYB ONLINE', 'ru': 'СЕТЕВОЙ РЕЖИМ', 'jp': 'オンラインモード',
    },
    'STABILITY PATCHES': {
        'fr': 'CORRECTIFS DE STABILITÉ', 'de': 'STABILITÄTS-PATCHES', 'it': 'PATCH DI STABILITÀ', 'es': 'PARCHES DE ESTABILIDAD',
        'pl': 'POPRAWKI STABILNOŚCI', 'ru': 'ПАТЧИ СТАБИЛЬНОСТИ', 'jp': '安定性パッチ',
    },
    'LOADING PATCHES': {
        'fr': 'CORRECTIFS DE CHARGEMENT', 'de': 'LADE-PATCHES', 'it': 'PATCH DI CARICAMENTO', 'es': 'PARCHES DE CARGA',
        'pl': 'POPRAWKI ŁADOWANIA', 'ru': 'ПАТЧИ ЗАГРУЗКИ', 'jp': '読み込みパッチ',
    },
    'ASYNC LOADING': {
        'fr': 'CHARGEMENT ASYNCHRONE', 'de': 'ASYNCHRONES LADEN', 'it': 'CARICAMENTO ASINCRONO', 'es': 'CARGA ASÍNCRONA',
        'pl': 'ŁADOWANIE ASYNCHRONICZNE', 'ru': 'АСИНХРОННАЯ ЗАГРУЗКА', 'jp': '非同期読み込み',
    },
    'DIAGNOSTICS': {
        'fr': 'DIAGNOSTIC', 'de': 'DIAGNOSE', 'it': 'DIAGNOSTICA', 'es': 'DIAGNÓSTICO',
        'pl': 'DIAGNOSTYKA', 'ru': 'ДИАГНОСТИКА', 'jp': '診断',
    },
    'VERBOSE LOG': {
        'fr': 'JOURNAL DÉTAILLÉ', 'de': 'AUSFÜHRLICHES PROTOKOLL', 'it': 'LOG DETTAGLIATO', 'es': 'REGISTRO DETALLADO',
        'pl': 'SZCZEGÓŁOWY DZIENNIK', 'ru': 'ПОДРОБНЫЙ ЖУРНАЛ', 'jp': '詳細ログ',
    },
    'LANGUAGE': {
        'fr': 'LANGUE', 'de': 'SPRACHE', 'it': 'LINGUA', 'es': 'IDIOMA',
        'pl': 'JĘZYK', 'ru': 'ЯЗЫК', 'jp': '言語',
    },
    'Online mode: auto, Steam or EOS. Restart required.': {
        'fr': 'Mode en ligne : auto, Steam ou EOS. Redémarrage requis.',
        'de': 'Online-Modus: Auto, Steam oder EOS. Neustart erforderlich.',
        'it': 'Modalità online: auto, Steam o EOS. Riavvio necessario.',
        'es': 'Modo en línea: auto, Steam o EOS. Requiere reinicio.',
        'pl': 'Tryb online: auto, Steam lub EOS. Wymagane ponowne uruchomienie.',
        'ru': 'Сетевой режим: auto, Steam или EOS. Требуется перезапуск.',
        'jp': 'オンラインモード: auto、Steam、EOS。要再起動。',
    },
    'Stability patches: crashes, disconnects, loading. Saved.': {
        'fr': 'Correctifs de stabilité : plantages, déconnexions, chargement. Enregistré.',
        'de': 'Stabilitäts-Patches: Abstürze, Trennungen, Laden. Gespeichert.',
        'it': 'Patch di stabilità: crash, disconnessioni, caricamento. Salvato.',
        'es': 'Parches de estabilidad: cierres, desconexiones, carga. Guardado.',
        'pl': 'Poprawki stabilności: awarie, rozłączenia, ładowanie. Zapisano.',
        'ru': 'Патчи стабильности: сбои, разрывы, загрузка. Сохранено.',
        'jp': '安定性パッチ: クラッシュ、切断、読み込み。保存済み。',
    },
    'Loading patches: mods and cross-play missions. Saved.': {
        'fr': 'Correctifs de chargement : mods et missions cross-play. Enregistré.',
        'de': 'Lade-Patches: Mods und Cross-Play-Missionen. Gespeichert.',
        'it': 'Patch di caricamento: mod e missioni cross-play. Salvato.',
        'es': 'Parches de carga: mods y misiones de juego cruzado. Guardado.',
        'pl': 'Poprawki ładowania: mody i misje cross-play. Zapisano.',
        'ru': 'Патчи загрузки: моды и кроссплей-миссии. Сохранено.',
        'jp': '読み込みパッチ: MODとクロスプレイミッション。保存済み。',
    },
    'Async loading: experimental background missions. Saved.': {
        'fr': 'Chargement asynchrone : missions en arrière-plan expérimentales. Enregistré.',
        'de': 'Asynchrones Laden: experimentelle Hintergrundmissionen. Gespeichert.',
        'it': 'Caricamento asincrono: missioni in background sperimentali. Salvato.',
        'es': 'Carga asíncrona: misiones en segundo plano experimentales. Guardado.',
        'pl': 'Ładowanie asynchroniczne: eksperymentalne misje w tle. Zapisano.',
        'ru': 'Асинхронная загрузка: экспериментальные фоновые миссии. Сохранено.',
        'jp': '非同期読み込み: 試験的なバックグラウンドミッション。保存済み。',
    },
    'Diagnostics: extra network and loading log details. Saved.': {
        'fr': 'Diagnostic : détails supplémentaires réseau et chargement dans le journal. Enregistré.',
        'de': 'Diagnose: zusätzliche Netzwerk- und Ladedetails im Protokoll. Gespeichert.',
        'it': 'Diagnostica: dettagli extra di rete e caricamento nel log. Salvato.',
        'es': 'Diagnóstico: más detalles de red y carga en el registro. Guardado.',
        'pl': 'Diagnostyka: dodatkowe szczegóły sieci i ładowania w dzienniku. Zapisano.',
        'ru': 'Диагностика: дополнительные детали сети и загрузки в журнале. Сохранено.',
        'jp': '診断: ネットワークと読み込みの詳細をログに追加。保存済み。',
    },
    'Verbose log: detailed SR4 Fix messages in log. Saved.': {
        'fr': 'Journal détaillé : messages détaillés de SR4 Fix dans le journal. Enregistré.',
        'de': 'Ausführliches Protokoll: detaillierte SR4-Fix-Meldungen im Protokoll. Gespeichert.',
        'it': 'Log dettagliato: messaggi dettagliati di SR4 Fix nel log. Salvato.',
        'es': 'Registro detallado: mensajes detallados de SR4 Fix en el registro. Guardado.',
        'pl': 'Szczegółowy dziennik: szczegółowe komunikaty SR4 Fix w dzienniku. Zapisano.',
        'ru': 'Подробный журнал: детальные сообщения SR4 Fix в журнале. Сохранено.',
        'jp': '詳細ログ: SR4 Fixの詳細メッセージをログに記録。保存済み。',
    },
    'Search friends...': {
        'fr': 'Rechercher des amis...', 'de': 'Freunde suchen...', 'it': 'Cerca amici...', 'es': 'Buscar amigos...',
        'pl': 'Szukaj znajomych...', 'ru': 'Поиск друзей...', 'jp': 'フレンドを検索...',
    },
    'No friends match your search': {
        'fr': 'Aucun ami ne correspond à votre recherche', 'de': 'Keine Freunde entsprechen deiner Suche', 'it': 'Nessun amico corrisponde alla ricerca', 'es': 'Ningún amigo coincide con la búsqueda',
        'pl': 'Brak znajomych pasujących do wyszukiwania', 'ru': 'Нет друзей по запросу', 'jp': '検索に一致するフレンドはいません',
    },
    'No friends in this filter (F1: all)': {
        'fr': 'Aucun ami dans ce filtre (F1 : tous)', 'de': 'Keine Freunde in diesem Filter (F1: alle)', 'it': 'Nessun amico in questo filtro (F1: tutti)', 'es': 'Ningún amigo en este filtro (F1: todos)',
        'pl': 'Brak znajomych w tym filtrze (F1: wszyscy)', 'ru': 'Нет друзей по фильтру (F1 — все)', 'jp': 'このフィルターにフレンドはいません (F1: すべて)',
    },
    'ALL': {
        'fr': 'TOUS', 'de': 'ALLE', 'it': 'TUTTI', 'es': 'TODOS',
        'pl': 'WSZYSCY', 'ru': 'ВСЕ', 'jp': 'すべて',
    },
    'STEAM': {
        'fr': 'STEAM', 'de': 'STEAM', 'it': 'STEAM', 'es': 'STEAM',
        'pl': 'STEAM', 'ru': 'STEAM', 'jp': 'STEAM',
    },
    'EPIC': {
        'fr': 'EPIC', 'de': 'EPIC', 'it': 'EPIC', 'es': 'EPIC',
        'pl': 'EPIC', 'ru': 'EPIC', 'jp': 'EPIC',
    },
    'Filter: Steam only': {
        'fr': 'Filtre : Steam uniquement', 'de': 'Filter: Nur Steam', 'it': 'Filtro: solo Steam', 'es': 'Filtro: solo Steam',
        'pl': 'Filtr: tylko Steam', 'ru': 'Фильтр: только Steam', 'jp': 'フィルター: Steamのみ',
    },
    'Filter: Epic only': {
        'fr': 'Filtre : Epic uniquement', 'de': 'Filter: Nur Epic', 'it': 'Filtro: solo Epic', 'es': 'Filtro: solo Epic',
        'pl': 'Filtr: tylko Epic', 'ru': 'Фильтр: только Epic', 'jp': 'フィルター: Epicのみ',
    },
    'Filter: all friends': {
        'fr': 'Filtre : tous les amis', 'de': 'Filter: Alle Freunde', 'it': 'Filtro: tutti gli amici', 'es': 'Filtro: todos los amigos',
        'pl': 'Filtr: wszyscy znajomi', 'ru': 'Фильтр: все друзья', 'jp': 'フィルター: すべてのフレンド',
    },
    'Steam friends list (Steam native mode).': {
        'fr': "Liste d'amis Steam (mode natif Steam).", 'de': 'Steam-Freundesliste (Steam-nativer Modus).', 'it': 'Lista amici Steam (modalità nativa Steam).', 'es': 'Lista de amigos de Steam (modo nativo de Steam).',
        'pl': 'Lista znajomych Steam (tryb natywny Steam).', 'ru': 'Список друзей Steam (родной режим Steam).', 'jp': 'Steamフレンドリスト（Steamネイティブモード）。',
    },
    'Steam friends list (cross-play with Epic friends is available).': {
        'fr': "Liste d'amis Steam (le cross-play avec les amis Epic est disponible).",
        'de': 'Steam-Freundesliste (Cross-Play mit Epic-Freunden ist verfügbar).',
        'it': 'Lista amici Steam (il cross-play con gli amici Epic è disponibile).',
        'es': 'Lista de amigos de Steam (el juego cruzado con amigos de Epic está disponible).',
        'pl': 'Lista znajomych Steam (dostępny cross-play ze znajomymi z Epic).',
        'ru': 'Список друзей Steam (доступен кроссплей с друзьями из Epic).',
        'jp': 'Steamフレンドリスト（Epicのフレンドとのクロスプレイに対応）。',
    },
    'Epic friends list (Epic Online Services, cross-play with Steam friends is available).': {
        'fr': "Liste d'amis Epic (Epic Online Services, le cross-play avec les amis Steam est disponible).",
        'de': 'Epic-Freundesliste (Epic Online Services, Cross-Play mit Steam-Freunden ist verfügbar).',
        'it': 'Lista amici Epic (Epic Online Services, il cross-play con gli amici Steam è disponibile).',
        'es': 'Lista de amigos de Epic (Epic Online Services, el juego cruzado con amigos de Steam está disponible).',
        'pl': 'Lista znajomych Epic (Epic Online Services, dostępny cross-play ze znajomymi ze Steam).',
        'ru': 'Список друзей Epic (Epic Online Services, доступен кроссплей с друзьями из Steam).',
        'jp': 'Epicフレンドリスト（Epic Online Services、Steamのフレンドとのクロスプレイに対応）。',
    },
    'Steam is not available. Start Steam and launch the game through Steam, or set mode=eos in sr4fix.ini to play through Epic Online Services.': {
        'fr': "Steam n'est pas disponible. Lancez Steam et le jeu via Steam, ou définissez mode=eos dans sr4fix.ini pour jouer via Epic Online Services.",
        'de': 'Steam ist nicht verfügbar. Starte Steam und das Spiel über Steam oder setze mode=eos in sr4fix.ini, um über Epic Online Services zu spielen.',
        'it': 'Steam non è disponibile. Avvia Steam e il gioco tramite Steam, oppure imposta mode=eos in sr4fix.ini per giocare tramite Epic Online Services.',
        'es': 'Steam no está disponible. Inicia Steam y el juego desde Steam, o establece mode=eos en sr4fix.ini para jugar mediante Epic Online Services.',
        'pl': 'Steam jest niedostępny. Uruchom Steam i grę przez Steam albo ustaw mode=eos w sr4fix.ini, aby grać przez Epic Online Services.',
        'ru': 'Steam недоступен. Запустите Steam и игру через Steam или установите mode=eos в sr4fix.ini, чтобы играть через Epic Online Services.',
        'jp': 'Steamが利用できません。SteamとゲームをSteam経由で起動するか、sr4fix.iniでmode=eosを設定してEpic Online Services経由でプレイしてください。',
    },
    'Epic Online Services is disabled while sr4fix.ini uses mode=steam. To play with Epic Games friends or cross-play, set mode=eos in sr4fix.ini and restart the game.': {
        'fr': 'Epic Online Services est désactivé tant que sr4fix.ini utilise mode=steam. Pour jouer avec des amis Epic Games ou en cross-play, définissez mode=eos dans sr4fix.ini et redémarrez le jeu.',
        'de': 'Epic Online Services ist deaktiviert, solange sr4fix.ini mode=steam verwendet. Um mit Epic-Games-Freunden oder im Cross-Play zu spielen, setze mode=eos in sr4fix.ini und starte das Spiel neu.',
        'it': 'Epic Online Services è disattivato finché sr4fix.ini usa mode=steam. Per giocare con amici Epic Games o in cross-play, imposta mode=eos in sr4fix.ini e riavvia il gioco.',
        'es': 'Epic Online Services está desactivado mientras sr4fix.ini use mode=steam. Para jugar con amigos de Epic Games o en juego cruzado, establece mode=eos en sr4fix.ini y reinicia el juego.',
        'pl': 'Epic Online Services jest wyłączone, dopóki sr4fix.ini używa mode=steam. Aby grać ze znajomymi z Epic Games lub w cross-playu, ustaw mode=eos w sr4fix.ini i uruchom grę ponownie.',
        'ru': 'Epic Online Services отключён, пока sr4fix.ini использует mode=steam. Чтобы играть с друзьями из Epic Games или в кроссплее, установите mode=eos в sr4fix.ini и перезапустите игру.',
        'jp': 'sr4fix.iniがmode=steamを使用している間、Epic Online Servicesは無効です。Epic Gamesのフレンドとプレイするかクロスプレイするには、sr4fix.iniでmode=eosを設定してゲームを再起動してください。',
    },
    'Could not join the Steam friend. Make sure the friend is hosting a joinable co-op game and try again.': {
        'fr': "Impossible de rejoindre l'ami Steam. Vérifiez qu'il héberge une partie co-op rejoignable et réessayez.",
        'de': 'Der Steam-Freund konnte nicht beigetreten werden. Stelle sicher, dass er ein beitretbares Koop-Spiel hostet, und versuche es erneut.',
        'it': "Impossibile unirsi all'amico Steam. Verifica che stia ospitando una partita co-op a cui è possibile unirsi e riprova.",
        'es': 'No se pudo unir al amigo de Steam. Asegúrate de que el amigo aloja una partida cooperativa a la que se pueda unir e inténtalo de nuevo.',
        'pl': 'Nie udało się dołączyć do znajomego ze Steam. Upewnij się, że znajomy hostuje dostępną grę kooperacyjną, i spróbuj ponownie.',
        'ru': 'Не удалось присоединиться к другу в Steam. Убедитесь, что друг проводит игру в кооперативе, к которой можно присоединиться, и попробуйте снова.',
        'jp': 'Steamのフレンドに参加できませんでした。フレンドが参加可能な協力プレイをホストしているか確認して、もう一度お試しください。',
    },
    'Could not join the Epic friend. Make sure the friend is hosting a joinable co-op game and try again.': {
        'fr': "Impossible de rejoindre l'ami Epic. Vérifiez qu'il héberge une partie co-op rejoignable et réessayez.",
        'de': 'Der Epic-Freund konnte nicht beigetreten werden. Stelle sicher, dass er ein beitretbares Koop-Spiel hostet, und versuche es erneut.',
        'it': "Impossibile unirsi all'amico Epic. Verifica che stia ospitando una partita co-op a cui è possibile unirsi e riprova.",
        'es': 'No se pudo unir al amigo de Epic. Asegúrate de que el amigo aloja una partida cooperativa a la que se pueda unir e inténtalo de nuevo.',
        'pl': 'Nie udało się dołączyć do znajomego z Epic. Upewnij się, że znajomy hostuje dostępną grę kooperacyjną, i spróbuj ponownie.',
        'ru': 'Не удалось присоединиться к другу в Epic. Убедитесь, что друг проводит игру в кооперативе, к которой можно присоединиться, и попробуйте снова.',
        'jp': 'Epicのフレンドに参加できませんでした。フレンドが参加可能な協力プレイをホストしているか確認して、もう一度お試しください。',
    },
    'Could not save the SR4 Fix setting to sr4fix.ini. Check that the game folder is writable.': {
        'fr': "Impossible d'enregistrer le paramètre SR4 Fix dans sr4fix.ini. Vérifiez que le dossier du jeu est accessible en écriture.",
        'de': 'Die SR4-Fix-Einstellung konnte nicht in sr4fix.ini gespeichert werden. Prüfe, ob der Spielordner beschreibbar ist.',
        'it': "Impossibile salvare l'impostazione di SR4 Fix in sr4fix.ini. Verifica che la cartella del gioco sia scrivibile.",
        'es': 'No se pudo guardar el ajuste de SR4 Fix en sr4fix.ini. Comprueba que la carpeta del juego se pueda escribir.',
        'pl': 'Nie udało się zapisać ustawienia SR4 Fix w sr4fix.ini. Sprawdź, czy folder gry jest zapisywalny.',
        'ru': 'Не удалось сохранить настройку SR4 Fix в sr4fix.ini. Проверьте, разрешена ли запись в папку игры.',
        'jp': 'SR4 Fixの設定をsr4fix.iniに保存できませんでした。ゲームフォルダーに書き込み権限があるか確認してください。',
    },
    'Could not save the SR4 Fix defaults to sr4fix.ini. Check that the game folder is writable.': {
        'fr': "Impossible d'enregistrer les paramètres par défaut de SR4 Fix dans sr4fix.ini. Vérifiez que le dossier du jeu est accessible en écriture.",
        'de': 'Die SR4-Fix-Standardeinstellungen konnten nicht in sr4fix.ini gespeichert werden. Prüfe, ob der Spielordner beschreibbar ist.',
        'it': 'Impossibile salvare le impostazioni predefinite di SR4 Fix in sr4fix.ini. Verifica che la cartella del gioco sia scrivibile.',
        'es': 'No se pudo guardar la configuración predeterminada de SR4 Fix en sr4fix.ini. Comprueba que la carpeta del juego se pueda escribir.',
        'pl': 'Nie udało się zapisać domyślnych ustawień SR4 Fix w sr4fix.ini. Sprawdź, czy folder gry jest zapisywalny.',
        'ru': 'Не удалось сохранить настройки SR4 Fix по умолчанию в sr4fix.ini. Проверьте, разрешена ли запись в папку игры.',
        'jp': 'SR4 Fixの既定値をsr4fix.iniに保存できませんでした。ゲームフォルダーに書き込み権限があるか確認してください。',
    },
    "Language: switches the game's native menus and text immediately.": {
        'fr': 'Langue : change immédiatement les menus et textes natifs du jeu.',
        'de': 'Sprache: wechselt die nativen Menüs und Texte des Spiels sofort.',
        'it': 'Lingua: cambia subito i menu e i testi nativi del gioco.',
        'es': 'Idioma: cambia al instante los menús y textos nativos del juego.',
        'pl': 'Język: natychmiast zmienia natywne menu i teksty gry.',
        'ru': 'Язык: сразу переключает родные меню и тексты игры.',
        'jp': '言語: ゲームのネイティブメニューとテキストを即座に切り替えます。',
    },
    'Language: if native menus do not change, restart the game.': {
        'fr': 'Langue : si les menus natifs ne changent pas, redémarrez le jeu.',
        'de': 'Sprache: Wenn sich die nativen Menüs nicht ändern, starte das Spiel neu.',
        'it': 'Lingua: se i menu nativi non cambiano, riavvia il gioco.',
        'es': 'Idioma: si los menús nativos no cambian, reinicia el juego.',
        'pl': 'Język: jeśli natywne menu się nie zmienią, uruchom grę ponownie.',
        'ru': 'Язык: если родные меню не изменились, перезапустите игру.',
        'jp': '言語: ネイティブのメニューが変わらない場合は、ゲームを再起動してください。',
    },
    'Subtitles: force English in cutscenes. Applies immediately.': {
        'fr': "Sous-titres : forcer l'anglais dans les cinématiques. Appliqué immédiatement.",
        'de': 'Untertitel: Erzwingt Englisch in Zwischensequenzen. Sofort wirksam.',
        'it': "Sottotitoli: forza l'inglese nelle cinematiche. Applicato subito.",
        'es': 'Subtítulos: fuerza el inglés en las cinemáticas. Se aplica al instante.',
        'pl': 'Napisy: wymuś angielski w przerywnikach. Działa od razu.',
        'ru': 'Субтитры: всегда английские в роликах. Применяется сразу.',
        'jp': '字幕: カットシーンで英語を強制します。即時反映されます。',
    },
    'Skip startup loading: no logos; menu sooner after a restart.': {
        'fr': 'Ignorer le chargement du démarrage : sans logos ; menu plus rapide après un redémarrage.',
        'de': 'Startladen überspringen: keine Logos; Menü schneller nach einem Neustart.',
        'it': 'Salta caricamento iniziale: niente loghi; menu più rapido dopo un riavvio.',
        'es': 'Omitir carga de inicio: sin logos; menú más rápido tras reiniciar.',
        'pl': 'Pomiń ładowanie startowe: bez logo; menu szybciej po ponownym uruchomieniu.',
        'ru': 'Пропуск стартовой загрузки: без логотипов; меню быстрее после перезапуска.',
        'jp': '起動時の読み込みをスキップ: ロゴなしで、再起動後にメニューが早く表示されます。',
    },
}

# Tags that r130 must cover in UA_TAGS: loading/save/autosave/notice, native
# dialogs, news ticker and the tag-keyed credits headings (all verified in US data).
REQUIRED_R130_TAGS: list[str] = [
    'AUTOSAVING',
    'CELL_PHONE_MUST_ADD_VEHICLES',
    'CELL_PHONE_NO_VEHICLES',
    'CELL_VEHICLE_DIALOG_NO_CASH_BODY',
    'CELL_VEHICLE_DIALOG_NO_CASH_HEADER',
    'CELL_VEHICLE_DIALOG_REPAIRS_HEADER',
    'COMMUNITY_LOADING',
    'CONTINUE_WITHOUT_SAVING',
    'CONTROL_QUIT_WITHOUT_SAVING',
    'COOP_SERVER_SAVEGAME_LOADING',
    'CREDITS_ADDITIONAL_CONTRIBUTION',
    'CREDITS_ADIA_DIGITAL_ART_CO_LTD',
    'CREDITS_AGORA_GAMES',
    'CREDITS_APM',
    'CREDITS_ART',
    'CREDITS_AUDIO',
    'CREDITS_AUDIO_VIDEO_TEAM',
    'CREDITS_BENELUX',
    'CREDITS_BLITZ_AGENCY',
    'CREDITS_CHARACTER_VOICE_TALENT',
    'CREDITS_CORE_TECHNOLOGY_GROUP',
    'CREDITS_DEEP_SILVER',
    'CREDITS_DEEP_SILVER_QA_TEAM',
    'CREDITS_DESIGN',
    'CREDITS_DEVELOPMENT_PARTNERS',
    'CREDITS_ENZYME_TESTING_LABS',
    'CREDITS_EXTRA_SPECIAL_THANKS',
    'CREDITS_FRAME_MACHINE',
    'CREDITS_FRANCE',
    'CREDITS_HEAVY_DUTY',
    'CREDITS_HIGH_VOLTAGE',
    'CREDITS_HIGH_VOLTAGE_ORIGINAL',
    'CREDITS_INTERNATIONAL_MARKETING',
    'CREDITS_ITALY',
    'CREDITS_MIDDLEWARE_AND_OPEN_SOURCE_CODE',
    'CREDITS_MISCELLANEOUS',
    'CREDITS_MORE_LEGAL_STUFF',
    'CREDITS_MOTION_CAPTURE_PERFORMERS',
    'CREDITS_MUSIC',
    'CREDITS_NORDICS',
    'CREDITS_NORTH_AMERICA',
    'CREDITS_ONESITE',
    'CREDITS_OUTSOURCING_PARTNERS',
    'CREDITS_PLASTIC_WAX',
    'CREDITS_PRIMARY_TEAM',
    'CREDITS_PRODUCTION',
    'CREDITS_PRODUCTION_BABIES',
    'CREDITS_PROGRAMMING',
    'CREDITS_QUALITY_ASSURANCE',
    'CREDITS_QUALITY_ASSURANCE_TEAM',
    'CREDITS_SCRATCH_IMAGE',
    'CREDITS_SPAIN',
    'CREDITS_SPECIAL_THANKS',
    'CREDITS_STUDIO_LEADERSHIP_AND_SUPPORT',
    'CREDITS_STUDIO_MANAGEMENT',
    'CREDITS_TEAM_MANAGEMENT',
    'CREDITS_TESTRONIC_LABS',
    'CREDITS_UNITED_KINGDOM',
    'CREDITS_VOICE_OVER_PRODUCTION',
    'CREDITS_VOLITION',
    'CREDITS_VOLTA',
    'CREDITS_WARNER_BROS_POST_PRODUCTION',
    'CREDITS_WINKING_ENTERTAINMENT_LTD',
    'DLC_STORE_DOWNLOAD_INSTALLED_CONFIRM',
    'DLC_STORE_LOADING',
    'DLC_STORE_PURCHASE_INSTALLED_CONFIRM',
    'DLC_STORE_SEASON_PASS_PREREQ_CONFIRM',
    'GALLERY_LOAD_SUCCESS',
    'GALLERY_SAVE_SUCCESS',
    'MENU_CHARACTER_OVERWRITE_CONFIRM',
    'MENU_CHARACTER_UPLOAD_CONFIRM',
    'MENU_OBJ_HOMIE_LOCKED_BODY',
    'MENU_OBJ_HOST_LOCK_BODY',
    'MENU_TITLE_CONFIRM',
    'MENU_WEAPON_RELOADING',
    'MM_LOAD_LOADING',
    'NEWSTICKER_LOCAL_MOTD_01',
    'NEWSTICKER_LOCAL_MOTD_03',
    'NEWSTICKER_LOCAL_MOTD_04',
    'NEWSTICKER_LOCAL_MOTD_05',
    'NEWSTICKER_LOCAL_MOTD_06',
    'NEWSTICKER_LOCAL_MOTD_07',
    'NEWSTICKER_LOCAL_MOTD_08',
    'NEWSTICKER_LOCAL_MOTD_09',
    'NEWSTICKER_LOCAL_MOTD_10',
    'NEWSTICKER_STORE_01',
    'NEWSTICKER_STORE_02',
    'NEWSTICKER_STORE_03',
    'NEWSTICKER_STORE_04',
    'NEWSTICKER_STORE_05',
    'NEWSTICKER_STORE_06',
    'NEWSTICKER_STORE_07',
    'NEWSTICKER_STORE_08',
    'NEWSTICKER_STORE_09',
    'NEWSTICKER_STORE_10',
    'NEWSTICKER_STORE_11',
    'NEWSTICKER_STORE_12',
    'NEWSTICKER_STORE_13',
    'NEWSTICKER_STORE_14',
    'NEWSTICKER_STORE_15',
    'NEWSTICKER_STORE_16',
    'NEWSTICKER_STORE_17',
    'NEWSTICKER_STORE_18',
    'NEWSTICKER_STORE_19',
    'NEWSTICKER_STORE_20',
    'NEWSTICKER_STORE_21',
    'NEWSTICKER_STORE_22',
    'PC_RECORD_MODE_ERROR_NO_CODEC',
    'POWERS_TUT_FINAL',
    'QUEST_NEW_OBJECTIVE_DENY',
    'SAVELOAD_AUTOSAVE_DEVICE_FULL',
    'SAVELOAD_AUTOSAVE_DEVICE_FULL_ERROR',
    'SAVELOAD_AUTOSAVE_LABEL',
    'SAVELOAD_AUTOSAVE_NO_DEVICE',
    'SAVELOAD_AUTOSAVE_OVERWRITE',
    'SAVELOAD_BAD_VERSION',
    'SAVELOAD_CHECK_FREE_SPACE',
    'SAVELOAD_DEVICE_UNAVAILABLE',
    'SAVELOAD_DEVICE_UNAVAILABLE_OPEN_DEVICE_SELECTOR',
    'SAVELOAD_ERROR',
    'SAVELOAD_FILE_NOT_LOADABLE',
    'SAVELOAD_FILE_NOT_OWNED',
    'SAVELOAD_HDR_CHEATS',
    'SAVELOAD_HDR_CHEATS_ENABLED',
    'SAVELOAD_HDR_DIFFICULTY',
    'SAVELOAD_HDR_HOODS',
    'SAVELOAD_HDR_MISSIONS',
    'SAVELOAD_HDR_STATUS',
    'SAVELOAD_MUST_SELECT_DEVICE',
    'SAVELOAD_MUST_SIGN_IN',
    'SAVELOAD_MUST_SIGN_IN_PROMPT',
    'SAVELOAD_NOT_ENOUGH_SLOTS_NEW',
    'SAVELOAD_NOT_ENOUGH_SLOTS_NEW_PS3',
    'SAVELOAD_NOT_ENOUGH_SPACE_AUTO_PS3',
    'SAVELOAD_NOT_ENOUGH_SPACE_NEW',
    'SAVELOAD_NOT_ENOUGH_SPACE_NEW_PS3',
    'SAVELOAD_NO_DEVICE',
    'SAVELOAD_NO_MISSIONS',
    'SAVELOAD_NO_PROFILE_FOUND',
    'SAVELOAD_OVERWRITE',
    'SAVELOAD_PRIMARY_SAVE_DEVICE_PULLED',
    'SAVELOAD_PROFILE_SUBTITLE',
    'SAVELOAD_SAVEFILE_CORRUPT_TITLE',
    'SAVELOAD_SAVE_DEVICE_UNAVAILABLE_FULL',
    'SAVELOAD_SAVE_FAILED',
    'SAVELOAD_SAVE_GAME_CONFIRM_EXPOSITION',
    'SAVELOAD_SAVE_GAME_DEVICE_FULL_EXPOSITION',
    'SAVELOAD_SAVE_GAME_TITLE',
    'SAVELOAD_SAVING_MESSAGE_EXPOSITION',
    'SAVELOAD_SAVING_MESSAGE_TITLE',
    'SAVELOAD_SIGN_IN',
    'SAVE_WARNING_BOOT',
    'SAVE_WARNING_GAME',
    'SAVE_WARNING_LEGAL',
    'SIGN_IN_AUTOSAVE_PROMPT',
    'START_GAME_OUT_OF_SAVE_SLOTS',
    'START_GAME_OUT_OF_STORAGE_SPACE',
    'STORE_NO_ITEMS_IN_CATEGORY',
    'TUT_VC_IN_GAME_LOAD',
]

# Optional expected US text for a few tags (guards against CRC/spec mistakes).
US_EXPECT = {
    "COOP_MENU_INVITE": "INVITE FRIEND",
    "MAINMENU_COOP": "CO-OP",
    "MENU_BACK": "BACK",
    "MENU_RESTORE_DEFAULTS": "RESTORE TO DEFAULTS",
    "SAVELOAD_SAVE_GAME": "SAVE GAME",
}


def crc_volition(tag: str) -> int:
    crc = 0
    for ch in tag.lower().encode("ascii"):
        crc ^= ch
        for _ in range(8):
            crc = (crc >> 1) ^ (0xEDB88320 if crc & 1 else 0)
    return crc & 0xFFFFFFFF


def parse_le_strings(path: str) -> dict[int, str]:
    b = open(path, "rb").read()
    magic, ver, nb, _sc = struct.unpack_from("<IHHI", b, 0)
    if magic != 0xA84C7F73:
        raise ValueError(f"{path}: bad magic {magic:#x}")
    recs: dict[int, str] = {}
    for i in range(nb):
        cnt, off = struct.unpack_from("<QQ", b, 12 + i * 16)
        if cnt == 0 or off == 0 or off + 8 * cnt > len(b):
            continue
        for o in struct.unpack_from("<%dQ" % cnt, b, off):
            if o == 0 or o + 4 > len(b):
                continue
            h, = struct.unpack_from("<I", b, o)
            end = o + 4
            while end + 1 < len(b) and b[end:end + 2] != b"\x00\x00":
                end += 2
            recs[h] = b[o + 4:end].decode("utf-16-le", "replace")
    return recs


def load_us_strings() -> dict[int, str]:
    us: dict[int, str] = {}
    files = sorted(glob.glob(os.path.join(str(MISC_DIR), "*_us.le_strings")))
    if not files:
        raise SystemExit(f"no *_us.le_strings files in {MISC_DIR}")
    for f in files:
        us.update(parse_le_strings(f))
    return us


def c_wide(s: str) -> str:
    out = ['L"']
    for ch in s:
        o = ord(ch)
        if ch == "\n":
            out.append('\\n')
        elif ch == '"':
            out.append('\\"')
        elif ch == "\\":
            out.append("\\\\")
        elif 0x20 <= o < 0x7F:
            out.append(ch)
        elif o <= 0xFFFF:
            out.append("\\u%04X" % o)
        else:
            o -= 0x10000
            out.append("\\u%04X\\u%04X" % (0xD800 + (o >> 10), 0xDC00 + (o & 0x3FF)))
    out.append('"')
    return "".join(out)


def c_utf8_octal(s: str) -> str:
    out = ['"']
    for b in s.encode("utf-8"):
        if b == 0x22:
            out.append('\\"')
        elif b == 0x5C:
            out.append("\\\\")
        elif 0x20 <= b < 0x7F:
            out.append(chr(b))
        else:
            out.append("\\%03o" % b)
    out.append('"')
    return "".join(out)


_LUA_LIT = r'"((?:[^"\\]|\\.)*)"'


def _lua_unescape(s: str) -> str:
    out = []
    i = 0
    mp = {"n": "\n", "t": "\t", "r": "\r", "\\": "\\", '"': '"', "'": "'"}
    while i < len(s):
        c = s[i]
        if c == "\\" and i + 1 < len(s) and s[i + 1] in mp:
            out.append(mp[s[i + 1]])
            i += 2
            continue
        out.append(c)
        i += 1
    return "".join(out)


def lua_ui_pairs() -> list[tuple[str, str, str]]:
    """(en, uk, source file) pairs the patched Lua scripts translate themselves."""
    import re
    d = ROOT / "tools" / "lua_ui" / "patched"
    out: list[tuple[str, str, str]] = []
    if not d.is_dir():
        return out
    pats = [
        re.compile(r"Sr4_(?:trl|L)\(\s*" + _LUA_LIT + r"\s*,\s*" + _LUA_LIT + r"\s*,?\s*\)", re.S),
        re.compile(r"Sr4_make_(?:cfg|invite)_row\(\s*[^,]+,\s*" + _LUA_LIT + r"\s*,\s*" + _LUA_LIT, re.S),
    ]
    for p in sorted(d.glob("*.lua")):
        s = p.read_text(encoding="utf-8")
        for pat in pats:
            for m in pat.finditer(s):
                en = _lua_unescape(m.group(1))
                uk = _lua_unescape(m.group(2))
                out.append((en, uk, p.name))
    return out


def check_ui_i18n() -> list[str]:
    """UI_I18N must cover every UA_TEXT key with all 7 languages, and nothing else."""
    bad: list[str] = []
    for en in sorted(UA_TEXT):
        langs = UI_I18N.get(en)
        if langs is None:
            bad.append(f"MISSING in UI_I18N: {en!r}")
            continue
        for lang in UI_I18N_LANGS:
            if not (langs.get(lang) or "").strip():
                bad.append(f"MISSING UI_I18N[{en!r}][{lang!r}]")
        unknown = sorted(set(langs) - set(UI_I18N_LANGS))
        if unknown:
            bad.append(f"UNKNOWN languages in UI_I18N[{en!r}]: {unknown}")
    for en in sorted(UI_I18N):
        if en not in UA_TEXT:
            bad.append(f"UI_I18N key not in UA_TEXT: {en!r}")
    return bad


def check_lua_pairs() -> list[str]:
    bad: list[str] = []
    seen = set()
    for en, uk, src in lua_ui_pairs():
        if not en or en in seen:
            continue
        seen.add(en)
        have = UA_TEXT.get(en)
        if have is None:
            bad.append(f"MISSING in UA_TEXT ({src}): {en!r} -> {uk!r}")
        elif have != uk:
            bad.append(f"MISMATCH in UA_TEXT ({src}): {en!r}: table {have!r} != Lua {uk!r}")
        langs = UI_I18N.get(en)
        if langs is None:
            bad.append(f"MISSING in UI_I18N ({src}): {en!r}")
        else:
            for lang in UI_I18N_LANGS:
                if not (langs.get(lang) or "").strip():
                    bad.append(f"MISSING UI_I18N[{lang!r}] ({src}): {en!r}")
    extra = sorted(set(UA_TEXT) - seen)
    if seen:
        print(f"Lua UI translation pairs: {len(seen)} checked, {len(bad)} problems, {len(extra)} extra raw entries")
    return bad


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true", help="verify translations against US data, do not write")
    ap.add_argument("--out", default=str(ROOT / "src"))
    args = ap.parse_args()

    us = load_us_strings()
    missing: list[str] = []
    for tag in sorted(UA_TAGS):
        h = crc_volition(tag)
        if h not in us:
            missing.append(tag)
        elif tag in US_EXPECT and us[h] != US_EXPECT[tag]:
            print(f"WARN {tag}: US text {us[h]!r} != expected {US_EXPECT[tag]!r}")
    if missing:
        print("Tags without a US string match (removed from table):", ", ".join(missing))
    tags = {t: ua for t, ua in UA_TAGS.items() if crc_volition(t) in us}
    entries = sorted(((crc_volition(t), ua) for t, ua in tags.items()), key=lambda x: x[0])
    hashes = [h for h, _ in entries]
    if len(set(hashes)) != len(hashes):
        raise SystemExit("duplicate tag hashes")
    raw = sorted(UA_TEXT.items())
    print(f"UA tags: {len(entries)}, raw texts: {len(raw)}")
    problems: list[str] = []

    # r130 required tag coverage (loading/save/autosave, dialogs, ticker, credits).
    req_present = [t for t in REQUIRED_R130_TAGS if t in UA_TAGS and crc_volition(t) in us]
    req_missing = [t for t in REQUIRED_R130_TAGS if t not in req_present]
    print(f"r130 required tags: {len(req_present)}/{len(REQUIRED_R130_TAGS)} present")
    for t in req_missing:
        problems.append(f"MISSING r130 required tag in UA_TAGS: {t}")
    for t in REQUIRED_R130_TAGS:
        if t in UA_TAGS and not UA_TAGS[t].strip():
            problems.append(f"EMPTY UA_TAGS value: {t}")

    # UI_I18N consistency: every UA_TEXT key needs all 7 languages and vice versa.
    problems += check_ui_i18n()
    n_langs = sum(1 for en in UI_I18N for lang in UI_I18N_LANGS
                  if (UI_I18N[en].get(lang) or "").strip())
    print(f"UI_I18N: {len(UI_I18N)} entries x {len(UI_I18N_LANGS)} languages ({n_langs} non-empty values)")

    bad_pairs = check_lua_pairs()
    for b in bad_pairs:
        print("WARN", b)
    for b in problems:
        print("WARN", b)
    if args.check:
        return 1 if (bad_pairs or missing or problems) else 0
    if bad_pairs:
        raise SystemExit("UA_TEXT/UI_I18N is out of sync with tools/lua_ui/patched/*.lua")
    if problems:
        raise SystemExit("localization table checks failed")

    out = Path(args.out)
    h_lines = [
        "/* sr4_loc_data.h - GENERATED by tools/loc/build_loc.py; do not edit. */",
        "#ifndef SR4_LOC_DATA_H",
        "#define SR4_LOC_DATA_H",
        "",
        "#include <wchar.h>",
        "",
        "typedef struct Sr4LocHashEntry { unsigned int hash; const wchar_t *text; } Sr4LocHashEntry;",
        "typedef struct Sr4LocTextEntry { const char *en; const char *uk; } Sr4LocTextEntry;",
        "",
        "extern const Sr4LocHashEntry g_sr4_loc_hash[];",
        "extern const int g_sr4_loc_hash_count;",
        "extern const Sr4LocTextEntry g_sr4_loc_text[];",
        "extern const int g_sr4_loc_text_count;",
        "",
        "#endif /* SR4_LOC_DATA_H */",
        "",
    ]
    c_lines = [
        "/* sr4_loc_data.c - GENERATED by tools/loc/build_loc.py; do not edit. */",
        "#include \"sr4_loc_data.h\"",
        "",
        "const Sr4LocHashEntry g_sr4_loc_hash[] = {",
    ]
    for h, ua in entries:
        c_lines.append("    { 0x%08Xu, %s }," % (h, c_wide(ua)))
    c_lines += [
        "};",
        "const int g_sr4_loc_hash_count = (int)(sizeof(g_sr4_loc_hash) / sizeof(g_sr4_loc_hash[0]));",
        "",
        "const Sr4LocTextEntry g_sr4_loc_text[] = {",
    ]
    for en, ua in raw:
        c_lines.append("    { %s, %s }," % (c_utf8_octal(en), c_utf8_octal(ua)))
    c_lines += [
        "};",
        "const int g_sr4_loc_text_count = (int)(sizeof(g_sr4_loc_text) / sizeof(g_sr4_loc_text[0]));",
        "",
    ]
    (out / "sr4_loc_data.h").write_text("\n".join(h_lines), encoding="utf-8", newline="\n")
    (out / "sr4_loc_data.c").write_text("\n".join(c_lines), encoding="utf-8", newline="\n")
    print("wrote", out / "sr4_loc_data.c")

    # All-language table for the mod's own UI strings (sorted by en byte order).
    ui_entries = sorted(UI_I18N.items(), key=lambda kv: kv[0].encode("utf-8"))
    ih_lines = [
        "/* sr4_ui_i18n_data.h - GENERATED by tools/loc/build_loc.py; do not edit. */",
        "#ifndef SR4_UI_I18N_DATA_H",
        "#define SR4_UI_I18N_DATA_H",
        "typedef struct Sr4UiI18nEntry {",
        "    const char *en; const char *uk;",
        "    const char *fr; const char *de; const char *it; const char *es; const char *pl;",
        "    const char *ru; const char *jp;",
        "} Sr4UiI18nEntry;",
        "extern const Sr4UiI18nEntry g_sr4_ui_i18n[];",
        "extern const int g_sr4_ui_i18n_count;",
        "#endif /* SR4_UI_I18N_DATA_H */",
        "",
    ]
    ic_lines = [
        "/* sr4_ui_i18n_data.c - GENERATED by tools/loc/build_loc.py; do not edit. */",
        "#include \"sr4_ui_i18n_data.h\"",
        "",
        "const Sr4UiI18nEntry g_sr4_ui_i18n[] = {",
    ]
    for en, langs in ui_entries:
        fields = [en, UA_TEXT[en], langs["fr"], langs["de"], langs["it"],
                  langs["es"], langs["pl"], langs["ru"], langs["jp"]]
        ic_lines.append("    { %s }," % ", ".join(c_utf8_octal(x) for x in fields))
    ic_lines += [
        "};",
        "const int g_sr4_ui_i18n_count = (int)(sizeof(g_sr4_ui_i18n) / sizeof(g_sr4_ui_i18n[0]));",
        "",
    ]
    (out / "sr4_ui_i18n_data.h").write_text("\n".join(ih_lines), encoding="utf-8", newline="\n")
    (out / "sr4_ui_i18n_data.c").write_text("\n".join(ic_lines), encoding="utf-8", newline="\n")
    print("wrote", out / "sr4_ui_i18n_data.c")
    return 0


if __name__ == "__main__":
    sys.exit(main())
