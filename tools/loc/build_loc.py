#!/usr/bin/env python3
"""Generate src/sr4_loc_data.c/.h: built-in Ukrainian localization tables.

Sources:
  * D:\\sr4-re\\extracted\\relected\\misc\\*_us.le_strings  (US tag hashes/text,
    used to verify that every translated tag really exists in the game data);
  * the translation dictionaries below (tag -> Ukrainian, raw English -> Ukrainian).

Tag hash = CrcVolition(tag.lower()) as used by sr_hv.exe (`get_localized_crc_for_tag`
0x4b5920 -> `loc_get` 0x4b5570). The runtime hook in src/sr4_loc.c returns the
Ukrainian wide string for a matching hash when sr4fix.ini [ui] language=uk.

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
}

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
    bad_pairs = check_lua_pairs()
    for b in bad_pairs:
        print("WARN", b)
    if args.check:
        return 1 if (bad_pairs or missing) else 0
    if bad_pairs:
        raise SystemExit("UA_TEXT is out of sync with tools/lua_ui/patched/*.lua")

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
    return 0


if __name__ == "__main__":
    sys.exit(main())
