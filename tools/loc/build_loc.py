#!/usr/bin/env python3
"""Generate src/sr4_loc_data.c/.h and src/sr4_ui_i18n_data.c/.h: localization tables.

Sources:
  * tools/loc/uk_strings.tsv - canonical full Ukrainian localization
    (hash, base, us_text, uk_text, status; one row per PC-loadable US hash,
    validated against the game's 23 *_us.le_strings tables);
  * D:\\sr4-re\\extracted\\relected\\misc\\*_us.le_strings  (US tag hashes/text,
    used to derive the canonical corpus and verify every row);
  * the raw UI strings below (UA_TEXT, English -> fr/de/it/es/pl/ru/jp/uk for
    the mod's own UI, emitted as g_sr4_loc_text[] and sr4_ui_i18n_data.c/.h).

Tag hash = CrcVolition(tag.lower()) as used by sr_hv.exe (`get_localized_crc_for_tag`
0x4b5920 -> `loc_get` 0x4b5570). The runtime hook in src/sr4_loc.c returns the
Ukrainian wide string for a matching hash when sr4fix.ini [ui] language=uk,
via a sorted 8-byte index {hash, offset} into a chunked NUL-terminated UTF-16
blob (src/sr4_loc_data.c). `UI_I18N` is emitted to g_sr4_ui_i18n[] for
sr4_ui_i18n_lookup() (src/sr4_ui_i18n.c), which serves the mod's custom UI
strings in every selectable language.

Usage: python tools/loc/build_loc.py [--check] [--uk-strings PATH] [--corpus DIR]
       (--check validates uk_strings.tsv against the corpus and fails on any
       gap, without writing files)
"""
from __future__ import annotations

import argparse
import collections
import glob
import os
import re
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MISC_DIR = Path(r"D:\sr4-re\extracted\relected\misc")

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
    'RUSSIAN': 'РУССКИЙ',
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
    'Subtitles: ON = force English; OFF = native subtitles. Live.': 'Субтитри: УВІМК. — англійською; ВИМК. — рідні субтитри. Одразу.',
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
    'RUSSIAN': {
        'fr': 'RUSSE', 'de': 'RUSSISCH', 'it': 'RUSSO', 'es': 'RUSO',
        'pl': 'ROSYJSKI', 'ru': 'РУССКИЙ', 'jp': 'ロシア語',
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
    'Subtitles: ON = force English; OFF = native subtitles. Live.': {
        'fr': 'Sous-titres : ACTIVÉ = anglais forcé ; DÉSACTIVÉ = natifs. Immédiat.',
        'de': 'Untertitel: EIN = Englisch erzwungen; AUS = native. Sofort.',
        'it': 'Sottotitoli: ATTIVO = forza inglese; DISATTIVATO = nativi. Subito.',
        'es': 'Subtítulos: ACTIVADO = fuerza inglés; DESACTIVADO = nativos. Ya.',
        'pl': 'Napisy: WŁ. = wymusza angielski; WYŁ. = rodzime. Od razu.',
        'ru': 'Субтитры: ВКЛ. = английские; ВЫКЛ. = родные. Сразу.',
        'jp': '字幕：オン＝英語を強制、オフ＝標準字幕。即時反映。',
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

# Tags that the r130 audit requires in the canonical uk_strings table: loading/save/autosave/notice, native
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


# ---------------------------------------------------------------------------
# Full Ukrainian localization corpus + canonical source (r133)
# ---------------------------------------------------------------------------
# Canonical source: tools/loc/uk_strings.tsv (UTF-8, LF, no BOM):
#   hash    lowercase 8-hex-digit loc_get hash (CrcVolition tag / US table id)
#   base    canonical US table owning the hash (BASE_PRIORITY)
#   us_text canonical English text from that table (escaped: \n \r \t \\)
#   uk_text Ukrainian translation (same escaping; empty for empty/pending)
#   status  ok | conflict | empty | pending
# Rows cover every PC-loadable US hash. platform_ggp/platform_nx64 are
# console placeholder tables that are never loaded on PC; hashes that appear
# only there are excluded (their PC-side overlaps resolve to platform_pc /
# the real tables by BASE_PRIORITY). status:
#   ok        translated (uk_text verified non-empty against the canonical US)
#   conflict  the hash has different US texts in two PC tables; uk_text is
#             the one resolved translation (base = first-registered table)
#   empty     US text is empty/whitespace only (uk_text empty; omitted from
#             the runtime table, the engine US table serves the blank text)
#   pending   not translated yet (uk_text empty; blocks --check + generation)
UK_STRINGS_COLUMNS = ("hash", "base", "us_text", "uk_text", "status")
UK_STATUSES = ("ok", "conflict", "empty", "pending")
# Base registration priority used to choose the canonical text when one hash
# appears in several tables (the first-registered table wins in the engine;
# all 7 PC conflicts resolve this way):
#   boot tables (0x4B66CE order = g_loc_table_names in src/sr4_loc.c),
#   platform_pc (boot), DLC tables (package callbacks, dlc1..dlc7),
#   voice/voice_script (loaded on demand), console placeholders last.
BASE_PRIORITY = (
    "static", "hud", "activity", "diversion", "mission", "menu",
    "multiplayer", "customize", "subtitle", "new_sr35", "optional_quests",
    "platform_pc",
    "dlc1", "dlc2", "dlc3", "dlc4", "dlc5", "dlc6", "dlc7",
    "voice", "voice_script",
    "platform_ggp", "platform_nx64",
)
NON_PC_BASES = frozenset(("platform_ggp", "platform_nx64"))
# The UTF-16 blob is emitted as separate wide string literals (MSVC limits a
# single literal to 64 KiB / 16,380 units; adjacent concatenation is limited
# too): pack whole NUL-terminated strings into chunks of at most this many
# UTF-16 units. Strings never straddle chunks.
UK_BLOB_CHUNK_UNITS = 2048
# Format/markup tokens preserved by the translation contract (same pattern as
# the r133 batch checker): [tags], {placeholders}, $vars, @@tokens, ^^ and
# printf-style % specifiers.
UK_TOKEN_RE = re.compile(
    r"\[[^\[\]]{1,60}\]|\{[^{}]+\}|\$[A-Za-z_][A-Za-z0-9_]*|@@[A-Za-z0-9_]+|\^\^|"
    r"%(?:\d+\$)?[-+0 #]*\d*(?:\.\d+)?(?:l?[sdfuixXc%]|%)")
# Number of non-blank PC-loadable hashes expected in the r133 corpus (sanity
# anchor against accidental corpus/table drift; the live corpus is authoritative).
UK_EXPECTED_ROWS = 28476
UK_EXPECTED_ACTIVE = 28466


def esc_tsv(s: str) -> str:
    return s.replace("\\", "\\\\").replace("\n", "\\n").replace("\r", "\\r").replace("\t", "\\t")


def unesc_tsv(s: str) -> str:
    out: list[str] = []
    i = 0
    while i < len(s):
        c = s[i]
        if c == "\\" and i + 1 < len(s):
            n = s[i + 1]
            if n == "n":
                out.append("\n"); i += 2; continue
            if n == "r":
                out.append("\r"); i += 2; continue
            if n == "t":
                out.append("\t"); i += 2; continue
            if n == "\\":
                out.append("\\"); i += 2; continue
        out.append(c)
        i += 1
    return "".join(out)


def load_le_corpus(corpus_dir: str | os.PathLike | None = None) -> dict[str, dict[int, str]]:
    """Parse every *_us.le_strings table under corpus_dir (default MISC_DIR)."""
    d = Path(corpus_dir) if corpus_dir else MISC_DIR
    files = sorted(glob.glob(os.path.join(str(d), "*_us.le_strings")))
    if not files:
        raise SystemExit(f"no *_us.le_strings files in {d}")
    tables: dict[str, dict[int, str]] = {}
    for f in files:
        base = os.path.basename(f)[:-len("_us.le_strings")]
        if base not in BASE_PRIORITY:
            raise SystemExit(f"unknown location table base {base!r} ({f})")
        tables[base] = parse_le_strings(f)
    return tables


def canonical_corpus(tables: dict[str, dict[int, str]]) -> dict:
    """Derive the canonical owner/text per hash + the PC-loadable hash set."""
    prio = {b: i for i, b in enumerate(BASE_PRIORITY)}
    per_hash: dict[int, list[tuple[str, str]]] = {}
    for base, recs in tables.items():
        for h, text in recs.items():
            per_hash.setdefault(h, []).append((base, text))
    entries: dict[int, dict] = {}
    conflicts: dict[int, dict[str, str]] = {}
    for h, lst in per_hash.items():
        lst.sort(key=lambda bt: prio[bt[0]])
        owner, en = lst[0]
        pc = [(b, t) for b, t in lst if b not in NON_PC_BASES]
        entries[h] = {"base": owner, "en": en, "bases": [b for b, _ in lst]}
        if len(set(t for _, t in pc)) > 1:
            conflicts[h] = dict(pc)
    pc_hashes = sorted(h for h, e in entries.items()
                       if any(b not in NON_PC_BASES for b in e["bases"]))
    return {"entries": entries, "pc_hashes": pc_hashes, "conflicts": conflicts}


def load_uk_strings(path: str | os.PathLike) -> tuple[list[dict], list[str]]:
    """Parse tools/loc/uk_strings.tsv; returns (rows, format_errors)."""
    errors: list[str] = []
    rows: list[dict] = []
    p = Path(path)
    if not p.is_file():
        return [], [f"uk_strings: missing file {p}"]
    raw_bytes = p.read_bytes()
    if raw_bytes.startswith(b"\xef\xbb\xbf"):
        errors.append("uk_strings: UTF-8 BOM is not allowed")
        raw_bytes = raw_bytes[3:]
    if b"\r" in raw_bytes:
        errors.append("uk_strings: CR bytes are not allowed (use LF line endings)")
    try:
        raw = raw_bytes.decode("utf-8")
    except UnicodeDecodeError as exc:
        return [], [f"uk_strings: not valid UTF-8: {exc}"]
    lines = raw.split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    if not lines:
        return [], ["uk_strings: empty file (header missing)"]
    hdr = lines[0].split("\t")
    if tuple(hdr) != UK_STRINGS_COLUMNS:
        errors.append(f"uk_strings:1: bad header {hdr!r}, expected {list(UK_STRINGS_COLUMNS)!r}")
    for ln, line in enumerate(lines[1:], 2):
        if line == "":
            errors.append(f"uk_strings:{ln}: blank line")
            continue
        parts = line.split("\t")
        if len(parts) != 5:
            errors.append(f"uk_strings:{ln}: expected 5 tab-separated columns, got {len(parts)} (raw tab in text?)")
            continue
        raw_hash, base, us_raw, uk_raw, status = parts
        row = {
            "line": ln, "hash_raw": raw_hash, "base": base, "status": status,
            "us_raw": us_raw, "uk_raw": uk_raw,
            "us_text": unesc_tsv(us_raw), "uk_text": unesc_tsv(uk_raw),
        }
        try:
            if len(raw_hash) != 8 or raw_hash.lower() != raw_hash:
                raise ValueError
            row["hash"] = int(raw_hash, 16)
        except ValueError:
            errors.append(f"uk_strings:{ln}: bad hash {raw_hash!r} (expected 8 lowercase hex digits)")
            continue
        rows.append(row)
    return rows, errors


def validate_uk_strings(corpus: dict, rows: list[dict]) -> dict:
    """Validate parsed uk_strings.tsv rows against the canonical corpus."""
    entries = corpus["entries"]
    pc_hashes = corpus["pc_hashes"]
    pc_set = set(pc_hashes)
    conflicts = corpus["conflicts"]
    prio = {b: i for i, b in enumerate(BASE_PRIORITY)}
    errors: list[str] = []
    seen: dict[int, dict] = {}
    for r in rows:
        h = r["hash"]
        tag = f"uk_strings:{r['line']} {r['hash_raw']}"
        if h in seen:
            errors.append(f"{tag}: duplicate hash (first on line {seen[h]['line']})")
            continue
        seen[h] = r
        if r["base"] not in prio:
            errors.append(f"{tag}: unknown base {r['base']!r}")
            continue
        if r["status"] not in UK_STATUSES:
            errors.append(f"{tag}: unknown status {r['status']!r}")
            continue
        if h not in pc_set:
            errors.append(f"{tag}: hash is not PC-loadable")
            continue
        e = entries[h]
        if r["base"] != e["base"]:
            errors.append(f"{tag}: base {r['base']!r} != canonical first-registered base {e['base']!r}")
        if r["us_text"] != e["en"]:
            errors.append(f"{tag}: us_text != corpus {e['base']} text {e['en'][:60]!r} (row {r['us_text'][:60]!r})")
        if esc_tsv(r["us_text"]) != r["us_raw"]:
            errors.append(f"{tag}: us_text not canonically escaped")
        if esc_tsv(r["uk_text"]) != r["uk_raw"]:
            errors.append(f"{tag}: uk_text not canonically escaped")
        if any(ord(c) < 0x20 and c not in "\n\r\t" for c in r["uk_text"]):
            errors.append(f"{tag}: uk_text contains a control character")
        st = r["status"]
        is_conflict = h in conflicts
        if st == "empty":
            if e["en"].strip():
                errors.append(f"{tag}: status empty but US text is not blank")
            if r["uk_text"] != "":
                errors.append(f"{tag}: status empty requires empty uk_text")
        elif st == "conflict":
            if not is_conflict:
                errors.append(f"{tag}: status conflict but the hash has one PC US text")
            elif not r["uk_text"].strip():
                errors.append(f"{tag}: conflict row has empty uk_text")
        elif st == "ok":
            if is_conflict:
                errors.append(f"{tag}: hash has conflicting PC US texts; status must be conflict")
            if not e["en"].strip():
                errors.append(f"{tag}: blank US text must use status empty")
            elif not r["uk_text"].strip():
                errors.append(f"{tag}: empty uk_text for non-blank US text (use pending)")
        elif st == "pending":
            if is_conflict:
                errors.append(f"{tag}: conflict hash cannot be pending (needs one resolved uk_text)")
            if r["uk_text"] != "":
                errors.append(f"{tag}: pending row must have empty uk_text")
            if not e["en"].strip():
                errors.append(f"{tag}: blank US text must use status empty, not pending")
        if st in ("ok", "conflict") and r["uk_text"]:
            en_t, uk_t = e["en"], r["uk_text"]
            en_nl, uk_nl = en_t.count("\n"), uk_t.count("\n")
            if en_nl != uk_nl:
                errors.append(f"{tag}: newline count differs (en {en_nl}, uk {uk_nl})")
            en_lead = len(en_t) - len(en_t.lstrip(" \t"))
            uk_lead = len(uk_t) - len(uk_t.lstrip(" \t"))
            en_trail = len(en_t) - len(en_t.rstrip(" \t"))
            uk_trail = len(uk_t) - len(uk_t.rstrip(" \t"))
            if en_lead != uk_lead or en_trail != uk_trail:
                errors.append(f"{tag}: leading/trailing whitespace differs "
                              f"(en {en_lead}/{en_trail}, uk {uk_lead}/{uk_trail})")
            if collections.Counter(UK_TOKEN_RE.findall(en_t)) != collections.Counter(UK_TOKEN_RE.findall(uk_t)):
                errors.append(f"{tag}: markup/format token multiset differs "
                              f"(en {sorted(UK_TOKEN_RE.findall(en_t))!r}, uk {sorted(UK_TOKEN_RE.findall(uk_t))!r})")
            if "\u2019" in uk_t or "\u2018" in uk_t:
                errors.append(f"{tag}: curly apostrophe in uk_text (use ASCII ')")
            if en_t.isupper() and any(ch.isalpha() for ch in en_t) and not uk_t.isupper():
                errors.append(f"{tag}: ALL-CAPS source must translate to ALL CAPS")
    missing = [h for h in pc_hashes if h not in seen]
    for h in missing[:20]:
        errors.append(f"uk_strings: missing PC hash {h:08x} ({entries[h]['base']} {entries[h]['en'][:50]!r})")
    if len(missing) > 20:
        errors.append(f"uk_strings: ... and {len(missing) - 20} more missing PC hashes")
    for h in [h for h in seen if h not in pc_set][:20]:
        errors.append(f"uk_strings: non-PC hash {h:08x}")
    for h in conflicts:
        r = seen.get(h)
        if r is None:
            errors.append(f"uk_strings: conflict hash {h:08x} missing")
        elif r["status"] not in ("conflict", "pending"):
            errors.append(f"uk_strings:{r['line']} {h:08x}: conflict hash has status {r['status']!r}")
    stats = {s: 0 for s in UK_STATUSES}
    for r in rows:
        if r["status"] in stats:
            stats[r["status"]] += 1
    return {"errors": errors, "missing": missing,
            "stats": stats, "seen": seen}


def print_uk_coverage(corpus: dict, val: dict) -> None:
    entries = corpus["entries"]
    seen = val["seen"]
    by_base: dict[str, dict[str, int]] = {}
    for h in corpus["pc_hashes"]:
        b = entries[h]["base"]
        d = by_base.setdefault(b, {"total": 0, "ok": 0, "conflict": 0, "empty": 0, "pending": 0})
        d["total"] += 1
        r = seen.get(h)
        if r and r["status"] in d:
            d[r["status"]] += 1
    st = val["stats"]
    total = sum(st.values())
    print(f"uk_strings.tsv: {total} rows (expected PC corpus {len(corpus['pc_hashes'])})  "
          f"ok={st['ok']} conflict={st['conflict']} empty={st['empty']} pending={st['pending']}  "
          f"conflicts resolved={len(corpus['conflicts'])}")
    print("  base                 total      ok conflict  empty pending  covered")
    for b in BASE_PRIORITY:
        d = by_base.get(b)
        if not d:
            continue
        cov = d["total"] - d["pending"]
        pct = 100.0 * cov / d["total"] if d["total"] else 100.0
        print(f"  {b:<20} {d['total']:>5} {d['ok']:>7} {d['conflict']:>8} {d['empty']:>6} "
              f"{d['pending']:>7}  {cov:>5} ({pct:.2f}%)")


def c_wide_body(s: str) -> str:
    """Escape a string for inside a wide L"..." literal (no surrounding quotes)."""
    out: list[str] = []
    for idx, ch in enumerate(s):
        o = ord(ch)
        if ch == "\\":
            out.append("\\\\")
        elif ch == '"':
            out.append('\\"')
        elif ch == "\n":
            out.append("\\n")
        elif ch == "\r":
            out.append("\\r")
        elif ch == "\t":
            out.append("\\t")
        elif 0x20 <= o < 0x7F:
            out.append(ch)
        elif 0x80 <= o <= 0x9F:
            # C1 controls cannot be written as \uXXXX in C (MSVC C3850);
            # emit a 3-digit octal escape (the UK glyph codes 0x80..0x85 land here).
            out.append("\\%03o" % o)
            # A decimal digit right after the escape warns under MSVC C4125;
            # close/reopen the wide literal to keep the build warning-free.
            if idx + 1 < len(s) and s[idx + 1].isdigit():
                out.append('" L"')
        elif o <= 0xFFFF:
            if 0xD800 <= o <= 0xDFFF:
                raise ValueError(f"lone surrogate U+{o:04X} in {s[:40]!r}")
            out.append("\\u%04X" % o)
        else:
            o -= 0x10000
            out.append("\\u%04X\\u%04X" % (0xD800 + (o >> 10), 0xDC00 + (o & 0x3FF)))
    return "".join(out)


# ---- native-engine Ukrainian glyph-code codec (mirror of src/sr4_uk_text.c)
# The runtime blob stores VF3 glyph-code units, not raw Unicode, so the game's
# patched bitmap fonts render Ukrainian natively. Strict mode accepts only real
# source Unicode characters (no passthrough of already-emitted glyph codes);
# see sr4_uk_encode_cp for the idempotent variant.
_UK_RAW_MAP: dict[int, tuple[int, ...]] = {
    0x0404: (0x80,), 0x0454: (0x81,), 0x0490: (0x82,), 0x0491: (0x83,),
    0x2014: (0x84,), 0x2192: (0x85,),
    0x00A9: (0xA9,), 0x00AB: (0xAB,), 0x00AE: (0xAE,), 0x00BA: (0xBA,),
    0x00BB: (0xBB,),
    0x0406: (0x49,), 0x0456: (0x69,), 0x0407: (0xCF,), 0x0457: (0xEF,),
    0x2116: (0x4E, 0xBA),  # № -> N + 0xBA
    0x0401: (0x124,), 0x0451: (0x165,),
    0x2013: (0x166,), 0x2018: (0x167,), 0x2019: (0x168,), 0x201A: (0x169,),
    0x201C: (0x16A,), 0x201D: (0x16B,), 0x201E: (0x16C,), 0x2026: (0x16D,),
    0x20AC: (0x16E,), 0x2122: (0x16F,), 0x25AF: (0x170,),
}


def uk_encode_cp_strict(cp: int) -> tuple[int, ...] | None:
    """Maps one raw Unicode code point to UK glyph-code units (() when
    dropped), or None when it has no native glyph mapping."""
    if (0x20 <= cp <= 0x7E) or cp in (0x09, 0x0A, 0x0D):
        return (cp,)
    if cp == 0x0301:
        return ()  # dropped (stress mark; verified not to affect layout)
    mapped = _UK_RAW_MAP.get(cp)
    if mapped is not None:
        return mapped
    if 0x0410 <= cp <= 0x044F:
        return (cp - 0x2EB,)
    return None


def uk_encode_units_strict(s: str) -> list[int]:
    """Encodes raw Unicode text to UK glyph-code units; raises ValueError on
    any unmappable character (lone surrogates, emoji, CJK, ...)."""
    out: list[int] = []
    for ch in s:
        cp = ord(ch)
        units = uk_encode_cp_strict(cp)
        if units is None:
            raise ValueError(f"U+{cp:04X} has no UK glyph mapping")
        out.extend(units)
    return out


def uk_decode_code(c: int) -> int:
    """Maps one UK glyph-code unit back to the Unicode character it draws."""
    if c < 0x80:
        return c
    special = {
        0x80: 0x0404, 0x81: 0x0454, 0x82: 0x0490, 0x83: 0x0491,
        0x84: 0x2014, 0x85: 0x2192,
        0xA9: 0x00A9, 0xAB: 0x00AB, 0xAE: 0x00AE, 0xBA: 0x00BA, 0xBB: 0x00BB,
        0xCF: 0x0407, 0xEF: 0x0457, 0x124: 0x0401, 0x165: 0x0451,
        0x166: 0x2013, 0x167: 0x2018, 0x168: 0x2019, 0x169: 0x201A,
        0x16A: 0x201C, 0x16B: 0x201D, 0x16C: 0x201E, 0x16D: 0x2026,
        0x16E: 0x20AC, 0x16F: 0x2122, 0x170: 0x25AF,
    }
    hit = special.get(c)
    if hit is not None:
        return hit
    if 0x125 <= c <= 0x164:
        return c + 0x2EB
    return c


def uk_decode_units(units: list[int]) -> str:
    return "".join(chr(uk_decode_code(u)) for u in units)


def build_uk_data(rows: list[dict]) -> dict:
    """Pack translated rows into a sorted index + chunked NUL-terminated blob.

    Each active row's raw UTF-8 uk_text is strict-encoded to UK glyph-code
    units (VF3 codes; sr4_uk_text.c). Identical encoded strings share one blob
    offset. Offsets are UTF-16 code unit positions in the logical concatenation
    of the chunks (chunk base + unit index inside that chunk); strings never
    straddle two chunks. An unmappable row aborts the build."""
    entries = sorted(((r["hash"], r["uk_text"]) for r in rows
                      if r["status"] in ("ok", "conflict")), key=lambda x: x[0])
    encoded_by_hash: dict[int, tuple[int, ...]] = {}
    for h, uk in entries:
        try:
            encoded_by_hash[h] = tuple(uk_encode_units_strict(uk))
        except ValueError as exc:
            raise SystemExit(f"Ukrainian row {h:08x} has no native glyph mapping: {exc}")
    chunks: list[dict] = []
    text_offset: dict[tuple[int, ...], int] = {}
    logical = 0
    cur: dict | None = None
    for h, _uk in entries:
        enc = encoded_by_hash[h]
        if enc in text_offset:
            continue
        units = len(enc) + 1  # incl. NUL
        if cur is None or (cur["strings"] and cur["units"] + units > UK_BLOB_CHUNK_UNITS):
            cur = {"base": logical, "strings": [], "units": 0}
            chunks.append(cur)
        text_offset[enc] = cur["base"] + cur["units"]
        cur["strings"].append("".join(chr(u) for u in enc))
        cur["units"] += units
        logical += units
    index = [(h, text_offset[encoded_by_hash[h]]) for h, _uk in entries]
    if logical > 0xFFFFFFFF:
        raise SystemExit("Ukrainian blob exceeds 32-bit UTF-16 offsets")
    return {"entries": entries, "encoded_by_hash": encoded_by_hash,
            "index": index, "chunks": chunks,
            "total_units": logical, "unique_strings": len(text_offset)}


# Reverse caption map (r135): the Wwise/audio caption callback hands raw
# English text to the HUD subtitle funnel (0x3D18F0) without going through
# loc_get, so sr4_loc.c translates it by exact English -> Ukrainian lookup.
# Keys come from the caption corpus bases (voice, subtitle, voice_script),
# packed into their own chunked UTF-16 blob; values are offsets into the
# existing UK glyph-coded blob above.
UK_CAPTION_BASES = ("voice", "subtitle", "voice_script")
UK_REV_EN_CHUNK_UNITS = 2048


def uk_fnv1a_utf16(s: str) -> int:
    """32-bit FNV-1a over UTF-16 code units (mirror of sr4_loc.c)."""
    h = 0x811C9DC5
    b = s.encode("utf-16-le")
    for i in range(0, len(b), 2):
        u = b[i] | (b[i + 1] << 8)
        h ^= u
        h = (h * 0x01000193) & 0xFFFFFFFF
    return h


def build_caption_rev(rows: list[dict], uk: dict) -> dict:
    """Build the exact English -> UK caption reverse map (r135).

    Keys: unique active us_text values among UK_CAPTION_BASES rows. When an
    English text has several Ukrainian variants, pick the most frequent one;
    ties prefer a variant present in the voice table, then the
    lexicographically smallest text. Identity mappings (uk_text == us_text)
    are skipped (the English text already displays natively). Values are the
    existing UK blob offsets of the chosen glyph-coded translation; EN keys
    are packed NUL-terminated into their own chunks (never straddling)."""
    offset_by_hash = dict(uk["index"])
    groups: dict[str, list[dict]] = {}
    for r in rows:
        if r["status"] not in ("ok", "conflict") or not r["uk_text"]:
            continue
        if r["base"] not in UK_CAPTION_BASES:
            continue
        groups.setdefault(r["us_text"], []).append(r)

    chosen: list[tuple[str, str, int]] = []  # (en, uk_text, uk_offset)
    multi = tie = 0
    for en, rs in sorted(groups.items()):
        variants: dict[str, list[dict]] = {}
        for r in rs:
            variants.setdefault(r["uk_text"], []).append(r)
        if len(variants) > 1:
            multi += 1
        def _rank(item: tuple[str, list[dict]]) -> tuple:
            text, vrs = item
            has_voice = any(x["base"] == "voice" for x in vrs)
            return (-len(vrs), 0 if has_voice else 1, text)
        best = min(variants.items(), key=_rank)
        if len(variants) > 1 and sum(1 for t, vrs in variants.items()
                                     if len(vrs) == len(best[1])) > 1:
            tie += 1
        uk_text, vrs = best
        if uk_text == en:
            continue
        chosen.append((en, uk_text, offset_by_hash[vrs[0]["hash"]]))

    chunks: list[dict] = []
    en_offset: dict[str, int] = {}
    logical = 0
    cur: dict | None = None
    max_wchars = 0
    for en, _uk_text, _uk_off in chosen:
        if any(ord(c) > 0xFFFF for c in en):
            raise SystemExit(f"caption reverse key has non-BMP chars: {en[:40]!r}")
        units = len(en) + 1
        if cur is None or (cur["strings"] and cur["units"] + units > UK_REV_EN_CHUNK_UNITS):
            cur = {"base": logical, "strings": [], "units": 0}
            chunks.append(cur)
        en_offset[en] = cur["base"] + cur["units"]
        cur["strings"].append(en)
        cur["units"] += units
        logical += units
        if len(en) > max_wchars:
            max_wchars = len(en)
    if logical > 0xFFFFFFFF:
        raise SystemExit("caption reverse EN blob exceeds 32-bit UTF-16 offsets")
    rev = [(uk_fnv1a_utf16(en), en_offset[en], uk_off)
           for en, _uk_text, uk_off in chosen]
    rev.sort(key=lambda x: (x[0], x[1], x[2]))
    return {"entries": rev, "chunks": chunks, "total_units": logical,
            "unique_keys": len(chosen), "multi_variant_en": multi,
            "tied_variant_en": tie, "max_wchars": max_wchars}


def c_wide(s: str) -> str:
    out = ['L"']
    for idx, ch in enumerate(s):
        o = ord(ch)
        if ch == "\n":
            out.append('\\n')
        elif ch == '"':
            out.append('\\"')
        elif ch == "\\":
            out.append("\\\\")
        elif 0x20 <= o < 0x7F:
            out.append(ch)
        elif 0x80 <= o <= 0x9F:
            out.append("\\%03o" % o)
            if idx + 1 < len(s) and s[idx + 1].isdigit():
                out.append('" L"')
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
    ap.add_argument("--check", action="store_true",
                    help="validate localizations against the US corpus; do not write files")
    ap.add_argument("--out", default=str(ROOT / "src"))
    ap.add_argument("--uk-strings", default=str(ROOT / "tools" / "loc" / "uk_strings.tsv"))
    ap.add_argument("--corpus", default=str(MISC_DIR),
                    help="directory containing the *_us.le_strings tables")
    args = ap.parse_args()

    # ---- mod UI strings (UA_TEXT / UI_I18N) --------------------------------
    raw = sorted(UA_TEXT.items())
    problems: list[str] = []
    problems += check_ui_i18n()
    n_langs = sum(1 for en in UI_I18N for lang in UI_I18N_LANGS
                  if (UI_I18N[en].get(lang) or "").strip())
    print(f"UI_I18N: {len(UI_I18N)} entries x {len(UI_I18N_LANGS)} languages ({n_langs} non-empty values)")
    bad_pairs = check_lua_pairs()
    for b in bad_pairs:
        print("WARN", b)
    for b in problems:
        print("WARN", b)

    # ---- full Ukrainian localization (uk_strings.tsv vs US corpus) ---------
    tables = load_le_corpus(args.corpus)
    corpus = canonical_corpus(tables)
    rows, fmt_errors = load_uk_strings(args.uk_strings)
    val = validate_uk_strings(corpus, rows)
    uk_errors = fmt_errors + val["errors"]
    if len(corpus["pc_hashes"]) != UK_EXPECTED_ROWS:
        uk_errors.append(f"corpus has {len(corpus['pc_hashes'])} PC-loadable hashes, "
                         f"expected {UK_EXPECTED_ROWS}")
    st = val["stats"]
    print(f"US corpus: {len(tables)} tables, {sum(len(t) for t in tables.values())} entries, "
          f"{len(corpus['entries'])} unique hashes, {len(corpus['pc_hashes'])} PC-loadable, "
          f"{len(corpus['conflicts'])} PC cross-table conflicts")
    print_uk_coverage(corpus, val)
    for e in uk_errors[:40]:
        print("ERROR", e)
    if len(uk_errors) > 40:
        print(f"... {len(uk_errors) - 40} more errors")
    ok_ui = not (bad_pairs or problems)
    ok_uk = not uk_errors and st["pending"] == 0
    if args.check:
        if not ok_ui:
            print("CHECK FAILED: mod UI string tables out of sync")
        if not ok_uk:
            gap = st["pending"] + len(val["missing"])
            print(f"CHECK FAILED: uk_strings.tsv has {st['pending']} pending rows, "
                  f"{len(val['missing'])} missing hashes, {len(uk_errors)} errors")
        else:
            print(f"CHECK OK: uk_strings.tsv covers all {len(corpus['pc_hashes'])} PC-loadable hashes "
                  f"({st['ok']} translated, {st['conflict']} resolved conflicts, {st['empty']} empty)")
        return 0 if (ok_ui and ok_uk) else 1
    if bad_pairs:
        raise SystemExit("UA_TEXT/UI_I18N is out of sync with tools/lua_ui/patched/*.lua")
    if problems:
        raise SystemExit("localization table checks failed")
    if uk_errors or st["pending"]:
        raise SystemExit(f"uk_strings.tsv is not complete: {st['pending']} pending, "
                         f"{len(uk_errors)} errors (run python tools/loc/build_loc.py --check)")

    out = Path(args.out)
    uk = build_uk_data(rows)
    rev = build_caption_rev(rows, uk)
    chunks = uk["chunks"]
    nchunks = len(chunks)
    rev_chunks = rev["chunks"]
    nrev_chunks = len(rev_chunks)
    h_lines = [
        "/* sr4_loc_data.h - GENERATED by tools/loc/build_loc.py; do not edit.",
        f" * Full Ukrainian localization for [ui] language=uk: {len(uk['index'])} tag hashes",
        f" * ({uk['unique_strings']} unique strings, {uk['total_units']} UTF-16 units, {nchunks} blob chunks)",
        f" * Reverse caption map: {rev['unique_keys']} unique EN keys ({rev['total_units']} UTF-16 units,",
        f" * {nrev_chunks} chunks) -> existing UK blob offsets; max EN key {rev['max_wchars']} units.",
        " * Blob strings are UK glyph-code units (VF3 charlist codes; see",
        " * sr4_uk_text.h) rendered natively by the patched engine bitmap fonts.",
        f" * from tools/loc/uk_strings.tsv ({len(rows)} rows). */",
        "#ifndef SR4_LOC_DATA_H",
        "#define SR4_LOC_DATA_H",
        "",
        "#include <wchar.h>",
        "",
        "/* Sorted (strictly ascending) hash -> UTF-16 unit offset into the logical",
        " * NUL-terminated blob formed by concatenating g_sr4_loc_blob_chunks[].",
        " * Strings are UK glyph-code units (VF3 charlist codes) and never",
        " * straddle chunks; resolve an offset with sr4_loc_blob_ptr(). */",
        "typedef struct Sr4LocHashEntry { unsigned int hash; unsigned int offset; } Sr4LocHashEntry;",
        "/* Raw mod-UI strings (UA_TEXT; sr4_loc_lookup_uk_text), not the engine tags. */",
        "typedef struct Sr4LocTextEntry { const char *en; const char *uk; } Sr4LocTextEntry;",
        "/* Reverse caption map (r135): HUD subtitle funnel (0x3D18F0) exact",
        " * English -> UK glyph-coded translation. Sorted by (hash, en_offset);",
        " * hash is FNV-1a 32-bit over the UTF-16 code units of the EN key.",
        " * en_offset indexes g_sr4_loc_rev_en_chunks via sr4_loc_rev_en_ptr();",
        " * uk_offset indexes g_sr4_loc_blob_chunks via sr4_loc_blob_ptr(). */",
        "typedef struct Sr4LocRevEntry { unsigned int hash; unsigned int en_offset; unsigned int uk_offset; } Sr4LocRevEntry;",
        "",
        "extern const Sr4LocHashEntry g_sr4_loc_hash[];",
        "extern const int g_sr4_loc_hash_count;",
        f"#define SR4_LOC_BLOB_CHUNK_COUNT {nchunks}",
        "extern const wchar_t *const g_sr4_loc_blob_chunks[SR4_LOC_BLOB_CHUNK_COUNT];",
        "extern const unsigned int g_sr4_loc_blob_chunk_base[SR4_LOC_BLOB_CHUNK_COUNT];",
        "extern const unsigned int g_sr4_loc_blob_units;",
        "/* NUL-terminated string at UTF-16 unit 'offset' of the logical blob",
        " * (offset must be a string start; invalid offsets return L\"\"). */",
        "const wchar_t *sr4_loc_blob_ptr(unsigned int offset);",
        "extern const Sr4LocRevEntry g_sr4_loc_rev[];",
        "extern const int g_sr4_loc_rev_count;",
        "extern const unsigned int g_sr4_loc_rev_max_wchars;",
        f"#define SR4_LOC_REV_EN_CHUNK_COUNT {nrev_chunks}",
        "extern const wchar_t *const g_sr4_loc_rev_en_chunks[SR4_LOC_REV_EN_CHUNK_COUNT];",
        "extern const unsigned int g_sr4_loc_rev_en_chunk_base[SR4_LOC_REV_EN_CHUNK_COUNT];",
        "extern const unsigned int g_sr4_loc_rev_en_units;",
        "/* NUL-terminated EN key at UTF-16 unit 'offset' of the reverse-map",
        " * EN blob (offset must be a key start; invalid offsets return L\"\"). */",
        "const wchar_t *sr4_loc_rev_en_ptr(unsigned int offset);",
        "extern const Sr4LocTextEntry g_sr4_loc_text[];",
        "extern const int g_sr4_loc_text_count;",
        "",
        "#endif /* SR4_LOC_DATA_H */",
        "",
    ]
    c_lines = [
        "/* sr4_loc_data.c - GENERATED by tools/loc/build_loc.py; do not edit.",
        f" * Source: tools/loc/uk_strings.tsv ({len(rows)} rows: "
        f"{st['ok']} ok, {st['conflict']} conflict, {st['empty']} empty).",
        f" * Index: {len(uk['index'])} entries; glyph-coded blob: {uk['unique_strings']} unique NUL-terminated strings,",
        f" * {uk['total_units']} UTF-16 units in {nchunks} chunks.",
        f" * Reverse caption map: {rev['unique_keys']} unique EN keys ({rev['total_units']} units,",
        f" * {nrev_chunks} chunks; {rev['multi_variant_en']} multi-variant EN, {rev['tied_variant_en']} ties). */",
        "#include \"sr4_loc_data.h\"",
        "",
        "const Sr4LocHashEntry g_sr4_loc_hash[] = {",
    ]
    for h, off in uk["index"]:
        c_lines.append("    { 0x%08Xu, %uu }," % (h, off))
    c_lines += [
        "};",
        "const int g_sr4_loc_hash_count = (int)(sizeof(g_sr4_loc_hash) / sizeof(g_sr4_loc_hash[0]));",
        "",
    ]
    for i, ch in enumerate(chunks):
        fixed = []
        bodies = [c_wide_body(s) for s in ch["strings"]]
        for j, b in enumerate(bodies):
            if j:
                fixed.append("\\000")
                # A literal decimal digit right after the \000 separator
                # triggers MSVC C4125; close/reopen the literal.
                if b and b[0].isdigit():
                    fixed.append('" L"')
            fixed.append(b)
        body = "".join(fixed) + "\\000"
        c_lines.append('static const wchar_t g_sr4_loc_blob_%03d[] = L"%s";' % (i, body))
    c_lines.append("")
    c_lines += [
        "const wchar_t *const g_sr4_loc_blob_chunks[SR4_LOC_BLOB_CHUNK_COUNT] = {",
    ]
    for i in range(nchunks):
        c_lines.append("    g_sr4_loc_blob_%03d," % i)
    c_lines += [
        "};",
        f"const unsigned int g_sr4_loc_blob_units = {uk['total_units']}u;",
        "const unsigned int g_sr4_loc_blob_chunk_base[SR4_LOC_BLOB_CHUNK_COUNT] = {",
    ]
    for ch in chunks:
        c_lines.append("    %uu," % ch["base"])
    c_lines += [
        "};",
        "",
        "const wchar_t *sr4_loc_blob_ptr(unsigned int offset) {",
        "    int lo = 0, hi = SR4_LOC_BLOB_CHUNK_COUNT - 1;",
        "    if (offset >= g_sr4_loc_blob_units || SR4_LOC_BLOB_CHUNK_COUNT <= 0) return L\"\";",
        "    while (lo < hi) {",
        "        int mid = (lo + hi + 1) >> 1;",
        "        if (g_sr4_loc_blob_chunk_base[mid] <= offset) lo = mid;",
        "        else hi = mid - 1;",
        "    }",
        "    return g_sr4_loc_blob_chunks[lo] + (offset - g_sr4_loc_blob_chunk_base[lo]);",
        "}",
        "",
        "const Sr4LocRevEntry g_sr4_loc_rev[] = {",
    ]
    for h, en_off, uk_off in rev["entries"]:
        c_lines.append("    { 0x%08Xu, %uu, %uu }," % (h, en_off, uk_off))
    c_lines += [
        "};",
        "const int g_sr4_loc_rev_count = (int)(sizeof(g_sr4_loc_rev) / sizeof(g_sr4_loc_rev[0]));",
        f"const unsigned int g_sr4_loc_rev_max_wchars = {rev['max_wchars']}u;",
        "",
    ]
    for i, ch in enumerate(rev_chunks):
        fixed = []
        bodies = [c_wide_body(s) for s in ch["strings"]]
        for j, b in enumerate(bodies):
            if j:
                fixed.append("\\000")
                if b and b[0].isdigit():
                    fixed.append('" L"')
            fixed.append(b)
        body = "".join(fixed) + "\\000"
        c_lines.append('static const wchar_t g_sr4_loc_rev_en_%03d[] = L"%s";' % (i, body))
    c_lines.append("")
    c_lines += [
        "const wchar_t *const g_sr4_loc_rev_en_chunks[SR4_LOC_REV_EN_CHUNK_COUNT] = {",
    ]
    for i in range(nrev_chunks):
        c_lines.append("    g_sr4_loc_rev_en_%03d," % i)
    c_lines += [
        "};",
        f"const unsigned int g_sr4_loc_rev_en_units = {rev['total_units']}u;",
        "const unsigned int g_sr4_loc_rev_en_chunk_base[SR4_LOC_REV_EN_CHUNK_COUNT] = {",
    ]
    for ch in rev_chunks:
        c_lines.append("    %uu," % ch["base"])
    c_lines += [
        "};",
        "",
        "const wchar_t *sr4_loc_rev_en_ptr(unsigned int offset) {",
        "    int lo = 0, hi = SR4_LOC_REV_EN_CHUNK_COUNT - 1;",
        "    if (offset >= g_sr4_loc_rev_en_units || SR4_LOC_REV_EN_CHUNK_COUNT <= 0) return L\"\";",
        "    while (lo < hi) {",
        "        int mid = (lo + hi + 1) >> 1;",
        "        if (g_sr4_loc_rev_en_chunk_base[mid] <= offset) lo = mid;",
        "        else hi = mid - 1;",
        "    }",
        "    return g_sr4_loc_rev_en_chunks[lo] + (offset - g_sr4_loc_rev_en_chunk_base[lo]);",
        "}",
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
    print(f"wrote {out / 'sr4_loc_data.c'} ({len(uk['index'])} index entries, "
          f"{uk['unique_strings']} unique strings, {uk['total_units']} units, {nchunks} chunks; "
          f"caption reverse map {rev['unique_keys']} EN keys, {rev['total_units']} EN units, "
          f"{nrev_chunks} chunks, {rev['multi_variant_en']} multi-variant, {rev['tied_variant_en']} ties)")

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
