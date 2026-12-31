// Writes docs/STORE_LISTINGS/<locale>.md for LiShi Mahjong from the texts below, with
// counts computed here (Unicode code points; Apple keywords in UTF-8 bytes) and hard limits
// checked: the script fails instead of writing a field that is too long.
//   node tools/store_listings/build_listings.js
// Every claim must be true for the shipped build. Sample code LS-5VSW-11BK is
// StudioBoard.SAMPLE_CODE (a real, playable board).
const fs = require('fs');
const path = require('path');

const OUT = path.join(__dirname, '..', '..', 'docs', 'STORE_LISTINGS');
const VERSION = '1.1.11';
const LIMITS = {name: 30, short: 80, subtitle: 30, promo: 170, description: 4000, keywords: 100, whatsNew: 500};
const chars = (s) => [...s].length;
const bytes = (s) => Buffer.byteLength(s, 'utf8');

const L = {
  en: {
    title: 'English (en)', locales: 'Google Play `en-US` (copy to `en-GB` / `en-AU` / `en-CA` if desired) · Apple `English (U.S.)` (copy to `English (U.K.)` etc.)',
    name: 'LiShi Mahjong Solitaire',
    short: 'Calm Mahjong Solitaire with large tiles. Play solo, 2-player, or build boards.',
    subtitle: 'Zen Tile Match · 1-2 Players',
    promo: 'New: Play Together – two players, one phone, one board. And Board Studio – build a board, our solver proves it can be cleared, share it as a code.',
    keywords: 'mahjong,solitaire,tile,match,puzzle,zen,brain,classic,offline,large,2 player,co-op,daily',
    description: `LiShi Mahjong is a calm Mahjong tile puzzle you can play on your own, side by side with someone you love, or on boards you build yourself.

PLAY TOGETHER
Two players share one phone, one board and one tray. Take turns, one tile each, and clear the board as a team. Finish the pair your partner started for a Team-up bonus. It works offline and needs no accounts: made for couples, friends, parents and kids, grandparents and grandchildren.

BOARD STUDIO
Build your own board: choose one of 10 shapes, how many tiles and how many layers. Before you play, the game's solver checks that the board can be cleared. Every board gets a short code – try LS-5VSW-11BK. Send yours to a friend and they play exactly the same board. Keep up to 30 boards in My boards.

FAIR BY PROOF
All 600 levels are checked by the same solver. A hint shows the next move of a solution the solver found, and says so when there was no time to check. If the solver proves the tiles left can't be cleared, the game tells you, and going back to the last solvable point costs nothing.

HOW TO PLAY
Tap a free tile (nothing on top, and its left or right side open) and it moves into the tray. Two identical tiles clear. Four unmatched tiles fill the tray, so the order you pick in matters.

600 LEVELS IN 6 WORLDS
Aurora Garden, Pearl Coast, Crystal Nocturne, Jade Bamboo Valley, Sunset Lotus Palace and Frostlight Village, with layered boards that grow as you travel.

A DAILY PUZZLE
A new board every day, the same for everyone and playable offline. The last 30 days stay in the archive.

WATCH YOUR WORLD BLOOM
Each new level earns a LiShi Light. Every 5 Lights reveal one of 60 discoveries in LiShi Bloom.

COMFORTABLE TO PLAY
• No timers, lives or energy
• Large Tiles, High Contrast, Reduce Motion, Dim Blocked Tiles and Soften Background
• Adjustable sound; vibration can be turned off
• 4 tile themes and 3 tile backs to collect

Coins earned in play buy Hints, Undos and Shuffles. Optional in-app purchases include coin packs and Remove Ads; every level can be finished without paying.

Available in English, Hebrew, Japanese, Korean, German, French, Spanish, Brazilian Portuguese, Traditional Chinese, Russian, Italian, Dutch, Polish, Turkish, Arabic, Indonesian, Thai, Vietnamese, Hindi and Swedish.`,
    notes: [
      'English is the source text. Check every claim against the build before uploading.',
      'Feature names match the game: Play Together, Board Studio, Team-up, My boards, LiShi Bloom, LiShi Light.',
      '"LS-5VSW-11BK" is a real code (StudioBoard.SAMPLE_CODE); keep it in sync if the sample changes.',
    ],
  },
  he: {
    title: 'Hebrew (he)', locales: 'Google Play `iw-IL` · Apple `Hebrew`',
    name: "LiShi מהג'ונג סוליטר",
    short: "מהג'ונג סוליטר רגוע עם אריחים גדולים. שחקו לבד, בשניים או בנו לוחות משלכם.",
    subtitle: 'התאמת אריחים · 1-2 שחקנים',
    promo: 'חדש: משחק בשניים – שני שחקנים, טלפון אחד ולוח אחד. וגם סטודיו לוחות – בונים לוח, הפותר מוכיח שאפשר לפנות אותו, ומשתפים אותו בקוד.',
    keywords: "מהג'ונג,סוליטר,אריחים,פאזל,בשניים,אופליין,רגוע,יומי",
    description: `LiShi Mahjong הוא פאזל אריחי מהג'ונג רגוע שאפשר לשחק לבד, יחד עם מישהו קרוב, או על לוחות שבונים בעצמכם.

משחק בשניים
שני שחקנים חולקים טלפון אחד, לוח אחד ומגש אחד. משחקים בתורות, אריח אחד כל אחד, ומפנים את הלוח כצוות. השלימו את הזוג שהשותף התחיל וקבלו בונוס עבודת צוות. עובד בלי אינטרנט ובלי חשבון: לזוגות, לחברים, להורים וילדים, לסבים ולנכדים.

סטודיו לוחות
בונים לוח משלכם: בוחרים אחת מ-10 צורות, כמה אריחים וכמה שכבות. לפני שמשחקים, הפותר של המשחק בודק שאפשר לפנות את הלוח. לכל לוח יש קוד קצר – נסו את LS-5VSW-11BK. שלחו את הקוד שלכם לחבר והוא ישחק בדיוק באותו הלוח. אפשר לשמור עד 30 לוחות בלוחות שלי.

הוגן, וזה מוכח
כל 600 השלבים נבדקו באותו פותר. רמז מראה את המהלך הבא בפתרון שהפותר מצא, ואומר כשלא היה זמן לבדוק. אם הפותר מוכיח שאי אפשר לפנות את האריחים שנשארו, המשחק אומר לכם, והחזרה לנקודה הפתירה האחרונה לא עולה כלום.

איך משחקים
מקישים על אריח פנוי (אין עליו כלום, והצד הימני או השמאלי שלו פנוי) והוא עובר למגש. שני אריחים זהים נעלמים. ארבעה אריחים בלי זוג ממלאים את המגש, ולכן הסדר חשוב.

600 שלבים ב-6 עולמות
גן הזוהר, חוף הפנינה, ליל הקריסטלים, עמק הבמבוק הירוק, ארמון הלוטוס בשקיעה וכפר אורות השלג, עם לוחות בשכבות שגדלים לאורך הדרך.

פאזל יומי
לוח חדש בכל יום, זהה לכולם, ואפשר לשחק בו בלי אינטרנט. 30 הימים האחרונים נשמרים בארכיון.

העולם שלכם פורח
כל שלב חדש מעניק אור LiShi. כל 5 אורות חושפים אחת מ-60 תגליות ב-LiShi Bloom.

נוח לשחק
• בלי טיימרים, חיים או אנרגיה
• אריחים גדולים, ניגודיות גבוהה, הפחתת תנועה, הכהיית אריחים חסומים ורקע רך
• שליטה בצליל, ואפשר לכבות רטט
• 4 ערכות אריחים ו-3 גבי אריחים לאסוף

מטבעות שצוברים במשחק קונים רמזים, ביטולי מהלך וערבובים. רכישות אופציונליות כוללות חבילות מטבעות והסרת פרסומות; את כל השלבים אפשר לסיים בלי לשלם.

זמין בעברית, אנגלית, יפנית, קוריאנית, גרמנית, צרפתית, ספרדית, פורטוגזית (ברזיל), סינית מסורתית, רוסית, איטלקית, הולנדית, פולנית, טורקית, ערבית, אינדונזית, תאילנדית, וייטנאמית, הינדי ושוודית.`,
    notes: [
      'Plural address (אתם) as in the game. World names must match he.json (check "חוף הפנינים", "לילה בדולחי", etc.).',
      'Accessibility option names should match the Settings screen wording exactly.',
    ],
  },
  ja: {
    title: 'Japanese (ja)', locales: 'Google Play `ja-JP` · Apple `Japanese`',
    name: 'LiShi 麻雀ソリティア',
    short: '大きな牌で見やすい麻雀ソリティア。1人でも2人でも遊べて、盤面作成と共有も。',
    subtitle: '大きな牌・1〜2人・盤面作成',
    promo: '新登場：ふたりで遊ぶ ― 1台のスマホ、1つの盤面をふたりで。ボードスタジオ ― 盤面を作ると、ソルバーがクリアできることを証明。コードで共有できます。',
    keywords: '麻雀,ソリティア,牌,パズル,脳トレ,オフライン,2人,協力,定番,デイリー',
    description: `LiShi Mahjong は、ひとりでも、大切な人と並んでも、自分で作った盤面でも遊べる、やさしい麻雀牌パズルです。

ふたりで遊ぶ
1台のスマホで、1つの盤面と1つのトレイをふたりで使います。1人1枚ずつ交代で選び、チームで盤面を消していきます。相手が置いた牌のペアをそろえるとチームワークボーナス。オフラインで、アカウントも不要。夫婦や友だち、親子、祖父母と孫に。

ボードスタジオ
10種類の形から1つを選び、牌の数と段数を決めて自分の盤面を作れます。遊ぶ前に、ゲームのソルバーがクリアできることを確認します。盤面ごとに短いコードがつきます（例：LS-5VSW-11BK）。友だちに送れば、まったく同じ盤面で遊べます。マイ盤面には30個まで保存できます。

公平さを証明
600レベルすべてを同じソルバーで確認済み。ヒントはソルバーが見つけた解き方の次の一手を示し、確認が間に合わなかったときはそう伝えます。残りの牌がクリアできないことをソルバーが証明したときは知らせてくれて、最後に解けた地点へ無料で戻れます。

遊び方
空いている牌（上に何もなく、左か右が空いている牌）をタップするとトレイへ。同じ牌が2枚そろうと消えます。そろわない牌が4枚でトレイがいっぱいになるので、選ぶ順番が大切です。

6つの世界に600レベル
オーロラガーデン、パールコースト、クリスタルノクターン、翡翠の竹の谷、夕焼けの蓮の宮殿、霜灯りの村。旅が進むほど盤面が大きく、段も高くなります。

デイリーパズル
毎日新しい盤面がひとつ。みんな同じ盤面で、オフラインでも遊べます。過去30日分はアーカイブに残ります。

庭が花開く
新しいレベルをクリアするたびにLiShiの光をひとつ。光5つで、LiShi Bloomの60の発見のひとつが現れます。

遊びやすさ
• タイマー、ライフ、スタミナなし
• 大きな牌、ハイコントラスト、動きを減らす、ふさがれた牌を暗く、背景をやわらかく
• 音量の調整、振動のオフ
• 集められる牌のテーマ4種と牌の裏面3種

プレイで貯めたコインでヒント、戻す、シャッフルが使えます。コインパックや広告の削除などのアプリ内課金は任意で、すべてのレベルは課金なしでクリアできます。

日本語、英語、ヘブライ語、韓国語、ドイツ語、フランス語、スペイン語、ブラジルポルトガル語、繁体字中国語、ロシア語、イタリア語、オランダ語、ポーランド語、トルコ語、アラビア語、インドネシア語、タイ語、ベトナム語、ヒンディー語、スウェーデン語に対応。`,
    notes: ['World names and option names must match ja.json; check "翡翠の竹の谷", "夕焼けの蓮の宮殿", "霜灯りの村".'],
  },
  ko: {
    title: 'Korean (ko)', locales: 'Google Play `ko-KR` · Apple `Korean`',
    name: 'LiShi 마작 솔리테어',
    short: '큰 타일로 편안한 마작 솔리테어. 혼자, 2인 협동, 나만의 보드 제작까지.',
    subtitle: '큰 타일 짝맞추기 · 1-2인용',
    promo: '새 기능: 함께 플레이 – 휴대폰 하나, 보드 하나로 두 사람이 함께. 보드 스튜디오 – 보드를 만들면 솔버가 클리어 가능함을 증명하고, 코드로 공유할 수 있어요.',
    keywords: '마작,솔리테어,타일,퍼즐,두뇌,오프라인,2인,협동,짝맞추기,데일리',
    description: `LiShi Mahjong은 혼자서도, 소중한 사람과 나란히도, 직접 만든 보드로도 즐길 수 있는 차분한 마작 패 퍼즐이에요.

함께 플레이
두 사람이 휴대폰 하나, 보드 하나, 트레이 하나를 함께 써요. 한 사람씩 번갈아 패를 하나씩 고르며 팀으로 보드를 치워요. 상대가 넣은 패의 짝을 맞추면 팀워크 보너스! 오프라인으로, 계정 없이 즐길 수 있어요. 커플, 친구, 부모와 아이, 조부모와 손주에게 딱 맞아요.

보드 스튜디오
10가지 모양 중 하나를 고르고 패 개수와 층수를 정해 나만의 보드를 만들어요. 플레이 전에 게임의 솔버가 보드를 클리어할 수 있는지 확인해요. 모든 보드에는 짧은 코드가 붙어요(예: LS-5VSW-11BK). 친구에게 보내면 똑같은 보드로 플레이할 수 있어요. 내 보드에는 30개까지 저장할 수 있어요.

증명된 공정함
600개 레벨 모두 같은 솔버로 확인했어요. 힌트는 솔버가 찾은 풀이의 다음 수를 보여 주고, 확인할 시간이 부족했을 때는 그렇다고 알려 줘요. 남은 패를 치울 수 없다는 것이 증명되면 알려 주고, 마지막으로 풀 수 있던 곳으로 무료로 돌아갈 수 있어요.

플레이 방법
빈 패(위에 아무것도 없고 왼쪽이나 오른쪽이 비어 있는 패)를 탭하면 트레이로 이동해요. 같은 패 두 개가 모이면 사라져요. 짝이 없는 패 4개로 트레이가 가득 차니 고르는 순서가 중요해요.

6개 세계, 600개 레벨
오로라 정원, 진주 해안, 크리스털 녹턴, 비취 대나무 계곡, 노을 연꽃 궁전, 서리빛 마을. 여행할수록 보드가 커지고 층이 높아져요.

데일리 퍼즐
매일 새로운 보드 하나. 모두에게 같은 보드이고 오프라인에서도 플레이할 수 있어요. 최근 30일은 기록실에 남아요.

피어나는 정원
새 레벨을 클리어할 때마다 LiShi의 빛을 얻어요. 빛 5개마다 LiShi Bloom의 60가지 발견 중 하나가 나타나요.

편안한 플레이
• 타이머, 생명, 에너지 없음
• 큰 패, 고대비, 움직임 줄이기, 막힌 패 어둡게, 배경 부드럽게
• 소리 조절, 진동 끄기
• 모을 수 있는 패 테마 4종과 패 뒷면 3종

플레이로 모은 코인으로 힌트, 되돌리기, 섞기를 사용해요. 코인 팩과 광고 제거 같은 인앱 구매는 선택 사항이며, 모든 레벨은 결제 없이 클리어할 수 있어요.

한국어, 영어, 히브리어, 일본어, 독일어, 프랑스어, 스페인어, 브라질 포르투갈어, 번체 중국어, 러시아어, 이탈리아어, 네덜란드어, 폴란드어, 튀르키예어, 아랍어, 인도네시아어, 태국어, 베트남어, 힌디어, 스웨덴어를 지원해요.`,
    notes: ['World and option names must match ko.json.'],
  },
  de: {
    title: 'German (de)', locales: 'Google Play `de-DE` · Apple `German`',
    name: 'LiShi Mahjong Solitaire',
    short: 'Entspanntes Mahjong Solitaire mit großen Steinen. Solo, zu zweit & Brett-Studio.',
    subtitle: 'Zen Steine · 1-2 Spieler',
    promo: 'Neu: Zu zweit spielen – zwei Spieler, ein Handy, ein Feld. Und das Brett-Studio – bau ein Brett, unser Löser beweist, dass es lösbar ist, und teil es per Code.',
    keywords: 'mahjong,solitär,solitaire,steine,rätsel,puzzle,gehirn,offline,groß,zu zweit,koop',
    description: `LiShi Mahjong ist ein entspanntes Mahjong-Steinrätsel – allein, zu zweit mit einem lieben Menschen oder auf Brettern, die du selbst baust.

ZU ZWEIT SPIELEN
Zwei Spieler teilen sich ein Handy, ein Feld und eine Ablage. Ihr wechselt euch ab, je ein Stein pro Zug, und räumt das Feld als Team ab. Wer das Paar des anderen vervollständigt, bekommt einen Teamwork-Bonus. Funktioniert offline und ohne Konto: für Paare, Freunde, Eltern und Kinder, Großeltern und Enkel.

BRETT-STUDIO
Bau dein eigenes Brett: Wähle eine von 10 Formen, die Zahl der Steine und der Ebenen. Bevor du spielst, prüft der Löser des Spiels, dass das Brett lösbar ist. Jedes Brett bekommt einen kurzen Code – probier LS-5VSW-11BK. Schick deinen einem Freund, und er spielt genau dasselbe Brett. In „Meine Bretter“ passen bis zu 30 Bretter.

FAIR, UND BEWIESEN
Alle 600 Level sind mit demselben Löser geprüft. Ein Tipp zeigt den nächsten Zug einer Lösung, die der Löser gefunden hat, und sagt es, wenn die Zeit zum Prüfen nicht reichte. Beweist der Löser, dass die restlichen Steine nicht mehr abgeräumt werden können, sagt dir das Spiel Bescheid, und zurück zum letzten lösbaren Punkt geht es gratis.

SO GEHT’S
Tippe einen freien Stein an (nichts liegt darauf, und seine linke oder rechte Seite ist frei), und er wandert in die Ablage. Zwei gleiche Steine verschwinden. Vier Steine ohne Paar füllen die Ablage – die Reihenfolge zählt.

600 LEVEL IN 6 WELTEN
Aurora-Garten, Perlenküste, Kristall-Nocturne, Jadebambus-Tal, Lotuspalast im Abendrot und Frostlicht-Dorf, mit Feldern in Ebenen, die unterwegs wachsen.

EIN TÄGLICHES RÄTSEL
Jeden Tag ein neues Feld, für alle gleich und offline spielbar. Die letzten 30 Tage bleiben im Archiv.

LASS DEINE WELT ERBLÜHEN
Jedes neue Level bringt ein LiShi-Licht. Je 5 Lichter enthüllen eine von 60 Entdeckungen in LiShi Bloom.

ANGENEHM ZU SPIELEN
• Keine Timer, Leben oder Energie
• Große Steine, Hoher Kontrast, Weniger Bewegung, Blockierte Steine abdunkeln und Weicher Hintergrund
• Einstellbarer Ton; Vibration abschaltbar
• 4 Stein-Designs und 3 Steinrückseiten zum Sammeln

Im Spiel verdiente Münzen kaufen Tipps, Zurück und Mischen. Optionale In-App-Käufe sind Münzpakete und Werbung entfernen; jedes Level ist ohne Bezahlen schaffbar.

Auf Deutsch, Englisch, Hebräisch, Japanisch, Koreanisch, Französisch, Spanisch, brasilianischem Portugiesisch, traditionellem Chinesisch, Russisch, Italienisch, Niederländisch, Polnisch, Türkisch, Arabisch, Indonesisch, Thailändisch, Vietnamesisch, Hindi und Schwedisch.`,
    notes: ['World names and option names must match de.json (e.g. "Kristall-Nocturne" may need a different world name — check de.json).'],
  },
  fr: {
    title: 'French (fr)', locales: 'Google Play `fr-FR` · Apple `French`',
    name: 'LiShi Mahjong Solitaire',
    short: 'Mahjong Solitaire calme à grandes tuiles. Jouez seul, à deux ou créez.',
    subtitle: 'Tuiles Zen · 1 à 2 joueurs',
    promo: 'Nouveau : Jouer à deux – deux joueurs, un téléphone, une grille. Studio de grilles – créez une grille, le solveur prouve qu’elle est faisable, partagez son code.',
    keywords: 'mahjong,solitaire,tuiles,puzzle,zen,cerveau,hors ligne,grandes,à deux,coop',
    description: `LiShi Mahjong est un puzzle de tuiles Mahjong apaisant, à jouer seul, à deux avec un proche, ou sur des grilles que vous créez vous-même.

JOUER À DEUX
Deux joueurs partagent un téléphone, une grille et un plateau. Jouez chacun votre tour, une tuile chacun, et videz la grille en équipe. Complétez la paire commencée par votre partenaire pour un bonus d’équipe. Sans connexion ni compte : pour les couples, les amis, les parents et les enfants, les grands-parents et les petits-enfants.

STUDIO DE GRILLES
Créez votre grille : choisissez une forme parmi 10, le nombre de tuiles et d’étages. Avant de jouer, le solveur du jeu vérifie que la grille est faisable. Chaque grille a un code court – essayez LS-5VSW-11BK. Envoyez le vôtre à un ami : il jouera exactement la même grille. Gardez jusqu’à 30 grilles dans Mes grilles.

ÉQUITABLE, C’EST PROUVÉ
Les 600 niveaux sont vérifiés par le même solveur. Un indice montre le coup suivant d’une solution trouvée par le solveur, et le signale quand il n’a pas eu le temps de vérifier. Si le solveur prouve que les tuiles restantes ne peuvent plus être retirées, le jeu vous le dit, et revenir au dernier point faisable est gratuit.

COMMENT JOUER
Touchez une tuile libre (rien dessus, et son côté gauche ou droit libre) : elle va dans le plateau. Deux tuiles identiques disparaissent. Quatre tuiles sans paire remplissent le plateau : l’ordre compte.

600 NIVEAUX, 6 MONDES
Jardin Aurore, Côte des Perles, Nocturne de cristal, Vallée du bambou de jade, Palais du lotus au couchant et Village de la lueur du givre, avec des grilles en étages qui grandissent au fil du voyage.

UN PUZZLE PAR JOUR
Une nouvelle grille chaque jour, la même pour tous, jouable hors ligne. Les 30 derniers jours restent dans les archives.

FAITES FLEURIR VOTRE MONDE
Chaque nouveau niveau rapporte une Lumière LiShi. Toutes les 5 Lumières, l’une des 60 découvertes de LiShi Bloom apparaît.

CONFORTABLE
• Pas de chrono, de vies ni d’énergie
• Grandes tuiles, Contraste élevé, Moins d’animations, Assombrir les tuiles bloquées et Adoucir le fond
• Son réglable ; vibrations désactivables
• 4 thèmes de tuiles et 3 dos de tuiles à collectionner

Les pièces gagnées en jouant achètent des Indices, des Annulations et des Mélanges. Les achats intégrés (packs de pièces, Supprimer les pubs) sont facultatifs ; chaque niveau peut être terminé sans payer.

Disponible en français, anglais, hébreu, japonais, coréen, allemand, espagnol, portugais du Brésil, chinois traditionnel, russe, italien, néerlandais, polonais, turc, arabe, indonésien, thaï, vietnamien, hindi et suédois.`,
    notes: ['In-game French uses "plateau" for the tray and "grille" for the board in the new Play Together/Studio strings; world and option names must match fr.json.'],
  },
  es: {
    title: 'Spanish (es)', locales: 'Google Play `es-ES` / `es-419` (review each) · Apple `Spanish (Spain)` / `Spanish (Mexico)`',
    name: 'LiShi Mahjong Solitaire',
    short: 'Mahjong Solitaire tranquilo con fichas grandes. Solo, 2 jugadores o crea.',
    subtitle: 'Fichas Zen · 1-2 Jugadores',
    promo: 'Nuevo: Jugar juntos – dos jugadores, un teléfono, un tablero. Estudio de tableros – crea un tablero, el solucionador demuestra que tiene solución, compártelo por código.',
    keywords: 'mahjong,solitario,fichas,puzzle,zen,mente,sin conexión,grandes,2 jugadores',
    description: `LiShi Mahjong es un puzzle de fichas Mahjong relajante para jugar solo, junto a alguien querido o en tableros que creas tú.

JUGAR JUNTOS
Dos jugadores comparten un teléfono, un tablero y una bandeja. Por turnos, una ficha cada uno, despejan el tablero en equipo. Completa la pareja que empezó tu compañero y gana un bonus de equipo. Funciona sin conexión y sin cuentas: para parejas, amigos, padres e hijos, abuelos y nietos.

ESTUDIO DE TABLEROS
Crea tu propio tablero: elige una de 10 formas, cuántas fichas y cuántas capas. Antes de jugar, el solucionador del juego comprueba que el tablero se puede despejar. Cada tablero tiene un código corto: prueba LS-5VSW-11BK. Envía el tuyo a un amigo y jugará exactamente el mismo tablero. Guarda hasta 30 tableros en Mis tableros.

JUSTO, Y DEMOSTRADO
Los 600 niveles están comprobados por el mismo solucionador. Una pista muestra el siguiente movimiento de una solución que encontró el solucionador, y avisa cuando no hubo tiempo para comprobarlo. Si el solucionador demuestra que las fichas restantes ya no se pueden despejar, el juego te lo dice, y volver al último punto con solución es gratis.

CÓMO SE JUEGA
Toca una ficha libre (nada encima y su lado izquierdo o derecho libre) y pasa a la bandeja. Dos fichas iguales desaparecen. Cuatro fichas sin pareja llenan la bandeja, así que el orden importa.

600 NIVELES EN 6 MUNDOS
Jardín Aurora, Costa de Perlas, Nocturno de Cristal, Valle del Bambú de Jade, Palacio del Loto al Atardecer y Aldea Luz de Escarcha, con tableros en capas que crecen durante el viaje.

UN PUZZLE DIARIO
Un tablero nuevo cada día, el mismo para todos y jugable sin conexión. Los últimos 30 días quedan en el archivo.

HAZ FLORECER TU MUNDO
Cada nivel nuevo te da una Luz de LiShi. Cada 5 Luces aparece uno de los 60 descubrimientos de LiShi Bloom.

CÓMODO DE JUGAR
• Sin temporizadores, vidas ni energía
• Fichas grandes, Alto contraste, Reducir movimiento, Oscurecer fichas bloqueadas y Suavizar fondo
• Sonido ajustable; la vibración se puede desactivar
• 4 temas de fichas y 3 reversos para coleccionar

Las monedas que ganas jugando compran Pistas, Deshacer y Mezclar. Las compras dentro de la app (paquetes de monedas, Quitar anuncios) son opcionales; todos los niveles se pueden terminar sin pagar.

Disponible en español, inglés, hebreo, japonés, coreano, alemán, francés, portugués de Brasil, chino tradicional, ruso, italiano, neerlandés, polaco, turco, árabe, indonesio, tailandés, vietnamita, hindi y sueco.`,
    notes: ['World and option names must match es.json.'],
  },
  'pt-BR': {
    title: 'Brazilian Portuguese (pt-BR)', locales: 'Google Play `pt-BR` · Apple `Portuguese (Brazil)`',
    name: 'LiShi Mahjong Solitaire',
    short: 'Mahjong Solitaire calmo com peças grandes. Jogue só, em 2 ou crie tabuleiros.',
    subtitle: 'Peças Zen · 1-2 Jogadores',
    promo: 'Novo: Jogar juntos – dois jogadores, um celular, um tabuleiro. Estúdio de tabuleiros – crie um tabuleiro, o solucionador prova que tem solução, compartilhe o código.',
    keywords: 'mahjong,paciência,peças,puzzle,zen,mente,offline,grandes,2 jogadores,coop',
    description: `LiShi Mahjong é um quebra-cabeça de peças Mahjong tranquilo para jogar sozinho, ao lado de alguém querido ou em tabuleiros que você mesmo cria.

JOGAR JUNTOS
Dois jogadores dividem um celular, um tabuleiro e uma bandeja. Revezem, uma peça cada um, e limpem o tabuleiro em equipe. Complete o par que seu parceiro começou para ganhar um bônus de equipe. Funciona off-line e sem conta: para casais, amigos, pais e filhos, avós e netos.

ESTÚDIO DE TABULEIROS
Crie seu tabuleiro: escolha um de 10 formatos, quantas peças e quantas camadas. Antes de jogar, o solucionador do jogo verifica se dá para limpar o tabuleiro. Cada tabuleiro tem um código curto – experimente LS-5VSW-11BK. Envie o seu para um amigo e ele joga exatamente o mesmo tabuleiro. Guarde até 30 tabuleiros em Meus tabuleiros.

JUSTO, E COMPROVADO
Os 600 níveis foram verificados pelo mesmo solucionador. Uma dica mostra o próximo lance de uma solução encontrada pelo solucionador e avisa quando não houve tempo de verificar. Se o solucionador prova que as peças restantes não podem mais ser limpas, o jogo avisa, e voltar ao último ponto com solução é grátis.

COMO JOGAR
Toque em uma peça livre (nada por cima e o lado esquerdo ou direito livre) e ela vai para a bandeja. Duas peças iguais somem. Quatro peças sem par enchem a bandeja, então a ordem importa.

600 NÍVEIS EM 6 MUNDOS
Jardim da Aurora, Costa das Pérolas, Noturno de Cristal, Vale do Bambu de Jade, Palácio do Lótus ao Pôr do Sol e Vila da Luz Gelada, com tabuleiros em camadas que crescem na jornada.

UM QUEBRA-CABEÇA POR DIA
Um tabuleiro novo todo dia, igual para todos e jogável off-line. Os últimos 30 dias ficam no arquivo.

VEJA SEU MUNDO FLORESCER
Cada nível novo dá uma Luz de LiShi. A cada 5 Luzes surge uma das 60 descobertas do LiShi Bloom.

CONFORTÁVEL DE JOGAR
• Sem cronômetros, vidas ou energia
• Peças grandes, Alto contraste, Reduzir movimento, Escurecer peças bloqueadas e Suavizar fundo
• Som ajustável; vibração pode ser desligada
• 4 temas de peças e 3 versos para colecionar

As moedas ganhas jogando compram Dicas, Desfazer e Embaralhar. Compras no app (pacotes de moedas, Remover anúncios) são opcionais; todo nível pode ser concluído sem pagar.

Disponível em português do Brasil, inglês, hebraico, japonês, coreano, alemão, francês, espanhol, chinês tradicional, russo, italiano, holandês, polonês, turco, árabe, indonésio, tailandês, vietnamita, hindi e sueco.`,
    notes: ['World and option names must match pt-BR.json.'],
  },
  'zh-Hant-TW': {
    title: 'Traditional Chinese (zh-Hant-TW)', locales: 'Google Play `zh-TW` · Apple `Chinese (Traditional)`',
    name: 'LiShi 麻將接龍',
    short: '大字清晰的經典麻將接龍。可單人放鬆、雙人同樂，還能自製牌陣並用代碼分享。',
    subtitle: '大字舒壓配對・1至2人同樂',
    promo: '全新：雙人同樂 ― 兩個人、一支手機、一局牌。還有牌陣工作室 ― 自己做牌陣，求解器證明可以清完，再用代碼分享。',
    keywords: '麻將,接龍,配對,益智,大字,離線,雙人,合作,舒壓,每日',
    description: `LiShi Mahjong 是悠閒的麻將牌益智遊戲：可以自己玩、和重要的人一起玩，也能玩自己製作的牌陣。

雙人同樂
兩個人共用一支手機、一局牌和一個托盤。輪流進行，每人每次選一張牌，一起把牌清光。幫隊友湊成對子，就能拿到合作獎勵。不需網路、不用帳號：適合情侶、朋友、親子，也適合祖孫一起玩。

牌陣工作室
自己打造牌陣：從 10 種形狀中選一種，再決定牌數和層數。開始前，遊戲的求解器會確認牌陣可以清完。每個牌陣都有一組短代碼，試試 LS-5VSW-11BK。把你的代碼傳給朋友，對方就能玩一模一樣的牌陣。「我的牌陣」最多可存 30 個。

公平，有證明
全部 600 個關卡都經過同一個求解器確認。提示會顯示求解器找到的解法的下一步；來不及確認時也會說明。若求解器證明剩下的牌已無法清完，遊戲會告訴你，而且回到最後可解處不用任何費用。

玩法
點選可選的牌（上面沒有牌，左側或右側空著），牌就會進入托盤。兩張相同的牌會消除。四張沒有成對的牌會塞滿托盤，所以選牌順序很重要。

6 個世界、600 個關卡
極光花園、珍珠海岸、水晶夜曲、翠竹幽谷、夕照蓮花宮與霜光小村，層疊的牌局會隨著旅程越來越大。

每日謎題
每天一局新牌，所有人都一樣，離線也能玩。最近 30 天會保留在檔案中。

讓你的世界綻放
每過一個新關卡就能得到一份 LiShi之光，每 5 份會在 LiShi Bloom 揭開 60 個發現之一。

輕鬆好玩
• 沒有計時、生命或體力
• 大型牌、高對比、減少動態效果、讓卡住的牌變暗、柔化背景
• 可調整音效，也能關閉震動
• 可收集 4 種牌面主題和 3 種牌背

遊戲中獲得的金幣可以購買提示、復原和洗牌。金幣包與移除廣告等 App 內購買皆為選購，所有關卡都能免付費完成。

支援繁體中文、英文、希伯來文、日文、韓文、德文、法文、西班牙文、巴西葡萄牙文、俄文、義大利文、荷蘭文、波蘭文、土耳其文、阿拉伯文、印尼文、泰文、越南文、印地文與瑞典文。`,
    notes: ['World and option names must match zh-Hant-TW.json.'],
  },
  ru: {
    title: 'Russian (ru)', locales: 'Google Play `ru-RU` · Apple `Russian`',
    name: 'LiShi Маджонг Пасьянс',
    short: 'Спокойный маджонг пасьянс с крупными фишками. Один, вдвоём или свой расклад.',
    subtitle: 'Крупные фишки · 1-2 игрока',
    promo: 'Новое: Играть вдвоём – два игрока, один телефон, одно поле. И Студия раскладов – создайте расклад, решатель докажет, что его можно пройти, и поделитесь кодом.',
    keywords: 'маджонг,пасьянс,фишки,головоломка,дзен,офлайн,вдвоём',
    description: `LiShi Mahjong – спокойная головоломка с фишками маджонга: играйте одни, вдвоём с близким человеком или на раскладах, которые создаёте сами.

ИГРАТЬ ВДВОЁМ
Два игрока делят один телефон, одно поле и один лоток. Ходите по очереди, по одной фишке, и очищайте поле командой. Завершите пару, начатую партнёром, и получите бонус за командную работу. Без интернета и без аккаунтов: для пар, друзей, родителей и детей, бабушек, дедушек и внуков.

СТУДИЯ РАСКЛАДОВ
Создайте свой расклад: выберите одну из 10 форм, число фишек и слоёв. Перед игрой решатель проверит, что расклад можно пройти. У каждого расклада есть короткий код – попробуйте LS-5VSW-11BK. Отправьте свой другу, и он сыграет точно такой же расклад. В «Моих раскладах» помещается до 30 раскладов.

ЧЕСТНО, И ЭТО ДОКАЗАНО
Все 600 уровней проверены тем же решателем. Подсказка показывает следующий ход решения, найденного решателем, и предупреждает, если проверить не хватило времени. Если решатель доказывает, что оставшиеся фишки уже не убрать, игра сообщит об этом, а вернуться к последней решаемой позиции можно бесплатно.

КАК ИГРАТЬ
Нажмите на свободную фишку (на ней ничего нет, а её левая или правая сторона свободна), и она перейдёт в лоток. Две одинаковые фишки исчезают. Четыре фишки без пары заполняют лоток, поэтому важен порядок.

600 УРОВНЕЙ В 6 МИРАХ
Сад Авроры, Жемчужный берег, Хрустальный ноктюрн, Долина нефритового бамбука, Лотосовый дворец на закате и Деревня морозных огней – с многослойными полями, которые растут по пути.

ГОЛОВОЛОМКА ДНЯ
Каждый день новое поле, одинаковое для всех и доступное без интернета. Последние 30 дней остаются в архиве.

ВАШ МИР РАСЦВЕТАЕТ
Каждый новый уровень приносит огонёк LiShi. Каждые 5 огоньков открывают одно из 60 открытий в LiShi Bloom.

УДОБНО ИГРАТЬ
• Без таймеров, жизней и энергии
• Крупные фишки, высокий контраст, меньше движения, затемнение заблокированных фишек и мягкий фон
• Настройка звука; вибрацию можно выключить
• 4 темы фишек и 3 рубашки для коллекции

Монеты, заработанные в игре, покупают подсказки, отмены и перемешивания. Встроенные покупки (наборы монет, отключение рекламы) необязательны; каждый уровень можно пройти без оплаты.

Доступно на русском, английском, иврите, японском, корейском, немецком, французском, испанском, бразильском португальском, традиционном китайском, итальянском, нидерландском, польском, турецком, арабском, индонезийском, тайском, вьетнамском, хинди и шведском.`,
    notes: ['World and option names must match ru.json.'],
  },
  it: {
    title: 'Italian (it)', locales: 'Google Play `it-IT` · Apple `Italian`',
    name: 'LiShi Mahjong Solitaire',
    short: 'Mahjong Solitaire rilassante a tessere grandi. Solo, in 2 o crea tavole.',
    subtitle: 'Tessere Zen · 1-2 Giocatori',
    promo: 'Novità: Gioca insieme – due giocatori, un telefono, una tavola. Studio tavole – crea una tavola, il risolutore dimostra che è completabile, condividila con un codice.',
    keywords: 'mahjong,solitario,tessere,puzzle,zen,mente,offline,grandi,2 giocatori,coop',
    description: `LiShi Mahjong è un tranquillo puzzle di tessere Mahjong da giocare da solo, accanto a una persona cara o su tavole create da te.

GIOCA INSIEME
Due giocatori condividono un telefono, una tavola e un vassoio. Giocate a turno, una tessera ciascuno, e svuotate la tavola in squadra. Completa la coppia iniziata dal tuo compagno per un bonus Gioco di squadra. Funziona offline e senza account: pensato per coppie, amici, genitori e figli, nonni e nipoti.

STUDIO TAVOLE
Crea la tua tavola: scegli una delle 10 forme, quante tessere e quanti strati. Prima di giocare, il risolutore del gioco verifica che la tavola possa essere completata. Ogni tavola riceve un codice breve: prova LS-5VSW-11BK. Invia il tuo a un amico e giocherà esattamente la stessa tavola. Conserva fino a 30 tavole in Le mie tavole.

EQUO E DIMOSTRATO
Tutti i 600 livelli sono controllati dallo stesso risolutore. Un suggerimento mostra la mossa successiva di una soluzione trovata dal risolutore e ti avvisa quando non c'è stato tempo per verificare. Se il risolutore dimostra che le tessere rimaste non possono essere completate, il gioco te lo dice e tornare all'ultimo punto risolvibile non costa nulla.

COME SI GIOCA
Tocca una tessera libera (nulla sopra e lato sinistro o destro aperto) e si sposta nel vassoio. Due tessere identiche spariscono. Quattro tessere senza coppia riempiono il vassoio, quindi l'ordine in cui scegli conta.

600 LIVELLI IN 6 MONDI
Giardino dell'Aurora, Costa delle Perle, Notturno di Cristallo, Valle di Bambù di Giada, Palazzo del Loto al Tramonto e Villaggio Luce di Brina, con tavole a strati che crescono durante il viaggio.

UN PUZZLE AL GIORNO
Una nuova tavola ogni giorno, uguale per tutti e giocabile offline. Gli ultimi 30 giorni restano nell'archivio.

GUARDA FIORIRE IL TUO MONDO
Ogni nuovo livello fa guadagnare una Luce LiShi. Ogni 5 Luci rivelano una delle 60 scoperte in LiShi Bloom.

COMODO DA GIOCARE
• Nessun timer, vita o energia
• Tessere grandi, Contrasto elevato, Riduci animazioni, Oscura tessere bloccate e Sfondo attenuato
• Audio regolabile; la vibrazione può essere disattivata
• 4 temi di tessere e 3 dorsi da collezionare

Le monete guadagnate giocando acquistano Suggerimenti, Annullamenti e Mescola. Gli acquisti in-app facoltativi includono pacchetti di monete e Rimuovi pubblicità; ogni livello può essere completato senza pagare.

Disponibile in italiano, inglese, ebraico, giapponese, coreano, tedesco, francese, spagnolo, portoghese brasiliano, cinese tradizionale, russo, olandese, polacco, turco, arabo, indonesiano, thailandese, vietnamita, hindi e svedese.`,
    notes: ['World and option names match it.json.'],
  },
  nl: {
    title: 'Dutch (nl)', locales: 'Google Play `nl-NL` · Apple `Dutch`',
    name: 'LiShi Mahjong Solitaire',
    short: 'Rustig Mahjong Solitaire met grote stenen. Alleen, met z’n 2 of bouw borden.',
    subtitle: 'Zen Stenen · 1-2 Spelers',
    promo: 'Nieuw: Samen spelen – twee spelers, één telefoon, één bord. En Bordenstudio – bouw een bord, onze oplosser bewijst dat het uit te spelen is, deel het met een code.',
    keywords: 'mahjong,solitaire,stenen,puzzel,zen,brein,offline,groot,2 spelers,samen',
    description: `LiShi Mahjong is een rustige Mahjong-stenenpuzzel om alleen te spelen, samen met iemand van wie je houdt, of op borden die je zelf bouwt.

SAMEN SPELEN
Twee spelers delen één telefoon, één bord en één bakje. Speel om de beurt, één steen per keer, en speel het bord als team leeg. Maak het paar af dat je partner begon voor een Teambonus. Werkt offline en zonder account: gemaakt voor stellen, vrienden, ouders en kinderen, grootouders en kleinkinderen.

BORDENSTUDIO
Bouw je eigen bord: kies een van de 10 vormen, het aantal stenen en het aantal lagen. Voordat je speelt, controleert de oplosser van het spel of het bord kan worden leeggespeeld. Elk bord krijgt een korte code – probeer LS-5VSW-11BK. Stuur de jouwe naar een vriend en hij speelt precies hetzelfde bord. Bewaar tot 30 borden in Mijn borden.

EERLIJK EN BEWEZEN
Alle 600 levels zijn gecontroleerd door dezelfde oplosser. Een hint toont de volgende zet van een oplossing die de oplosser heeft gevonden, en meldt het als er geen tijd was om te controleren. Als de oplosser bewijst dat de overgebleven stenen niet meer leeggespeeld kunnen worden, zegt het spel dat, en teruggaan naar het laatste oplosbare punt kost niets.

ZO SPEEL JE
Tik op een vrije steen (niets erbovenop en de linker- of rechterkant vrij) en hij gaat naar het bakje. Twee identieke stenen verdwijnen. Vier stenen zonder paar vullen het bakje, dus de volgorde waarin je kiest telt.

600 LEVELS IN 6 WERELDEN
Auroratuin, Parelkust, Kristallen Nocturne, Jaden Bamboevallei, Lotuspaleis bij Zonsondergang en Vorstlichtdorp, met gelaagde borden die groeien tijdens je reis.

EEN DAGELIJKSE PUZZEL
Elke dag een nieuw bord, voor iedereen gelijk en offline speelbaar. De laatste 30 dagen blijven in het archief.

ZIE JE WERELD BLOEIEN
Elk nieuw level levert een LiShi-Licht op. Elke 5 Lichten onthullen een van de 60 ontdekkingen in LiShi Bloom.

COMFORTABEL SPELEN
• Geen timers, levens of energie
• Grote stenen, Hoog contrast, Minder beweging, Geblokkeerde stenen dimmen en Achtergrond verzachten
• Instelbaar geluid; trillen kan worden uitgeschakeld
• 4 steenthema's en 3 achterkanten om te verzamelen

Munten die je al spelend verdient kopen Hints, Ongedaan maken en Schudden. Optionele in-app aankopen zijn muntenpakketten en Reclame verwijderen; elk level is uit te spelen zonder te betalen.

Beschikbaar in het Nederlands, Engels, Hebreeuws, Japans, Koreaans, Duits, Frans, Spaans, Braziliaans Portugees, Traditioneel Chinees, Russisch, Italiaans, Pools, Turks, Arabisch, Indonesisch, Thais, Vietnamees, Hindi en Zweeds.`,
    notes: ['World and option names match nl.json.'],
  },
  pl: {
    title: 'Polish (pl)', locales: 'Google Play `pl-PL` · Apple `Polish`',
    name: 'LiShi Mahjong Solitaire',
    short: 'Spokojny Mahjong Solitaire z dużymi kamieniami. Solo, we dwoje lub własne.',
    subtitle: 'Duże kamienie · 1-2 graczy',
    promo: 'Nowość: Zagrajcie razem – dwoje graczy, jeden telefon, jedna plansza. I Studio Plansz – stwórz planszę, solver udowodni jej rozwiązywalność, udostępnij kod.',
    keywords: 'mahjong,pasjans,kamienie,puzzle,łamigłówka,zen,offline,2 graczy,kooperacja',
    description: `LiShi Mahjong to spokojna łamigłówka z kamieniami mahjonga, w którą możesz grać samodzielnie, ramię w ramię z kimś bliskim lub na planszach stworzonych przez siebie.

ZAGRAJCIE RAZEM
Dwoje graczy dzieli jeden telefon, jedną planszę i jedną tackę. Grajcie na zmianę, po jednym kamieniu, i oczyśćcie planszę jako zespół. Dokończ parę rozpoczętą przez partnera, aby zdobyć bonus współpracy. Działa offline i bez konta: dla par, przyjaciół, rodziców i dzieci, dziadków i wnuków.

STUDIO PLANSZ
Zbuduj własną planszę: wybierz jeden z 10 kształtów, liczbę kamieni i warstw. Przed grą solver sprawdza, czy planszę da się oczyścić. Każda plansza dostaje krótki kod – wypróbuj LS-5VSW-11BK. Wyślij swój znajomemu, a zagra dokładnie na tej samej planszy. Zachowaj do 30 plansz w Moich planszach.

UCZCIWIE I Z DOWODEM
Wszystkie 600 poziomów sprawdza ten sam solver. Podpowiedź pokazuje kolejny ruch rozwiązania znalezionego przez solver i informuje, gdy zabrakło czasu na sprawdzenie. Jeśli solver udowodni, że pozostałych kamieni nie da się już oczyścić, gra Ci o tym powie, a powrót do ostatniego rozwiązywalnego momentu nic nie kosztuje.

JAK GRAĆ
Dotknij wolnego kamienia (nic na nim nie leży, a lewa lub prawa strona jest wolna), aby trafił na tackę. Dwa identyczne kamienie znikają. Cztery kamienie bez pary zapełniają tackę, więc kolejność wyboru ma znaczenie.

600 POZIOMÓW W 6 ŚWIATACH
Ogród Zorzy, Perłowe Wybrzeże, Kryształowy Nokturn, Dolina Nefrytowego Bambusa, Pałac Lotosu o Zachodzie i Wioska Mroźnego Światła – z wielowarstwowymi planszami rosnącymi w trakcie podróży.

CODZIENNA ŁAMIGŁÓWKA
Codziennie nowa plansza, taka sama dla wszystkich i dostępna offline. Ostatnie 30 dni zostaje w archiwum.

ZOBACZ, JAK ROZKWITA TWÓJ ŚWIAT
Każdy nowy poziom daje Światło LiShi. Co 5 Świateł odkrywa jedno z 60 odkryć w LiShi Bloom.

WYGODNA GRA
• Bez zegarów, żyć i energii
• Duże kamienie, Wysoki kontrast, Ogranicz ruch, Przyciemnij zablokowane i Złagodź tło
• Regulacja dźwięku; wibracje można wyłączyć
• 4 motywy kamieni i 3 rewersy do zebrania

Monety zdobywane w grze kupują Podpowiedzi, Cofnięcia i Przetasowania. Opcjonalne zakupy w aplikacji obejmują pakiety monet i Usuń reklamy; każdy poziom można ukończyć bez płacenia.

Dostępna po polsku, angielsku, hebrajsku, japońsku, koreańsku, niemiecku, francusku, hiszpańsku, portugalsku (Brazylia), chińsku tradycyjnym, rosyjsku, włosku, niderlandzku, turecku, arabsku, indonezyjsku, tajsku, wietnamsku, hindi i szwedzku.`,
    notes: ['World and option names match pl.json.'],
  },
  tr: {
    title: 'Turkish (tr)', locales: 'Google Play `tr-TR` · Apple `Turkish`',
    name: 'LiShi Mahjong Solitaire',
    short: 'Büyük taşlı sakin Mahjong Solitaire. Tek, 2 kişi veya kendi tahtanı oluştur.',
    subtitle: 'Büyük Taşlar · 1-2 Oyuncu',
    promo: 'Yeni: Birlikte Oyna – iki oyuncu, bir telefon, bir tahta. Tahta Stüdyosu – tahta oluştur, çözücü temizlenebileceğini kanıtlasın, kodla paylaş.',
    keywords: 'mahjong,solitaire,taş,bulmaca,zen,zeka,çevrimdışı,büyük,2 kişilik,günlük',
    description: `LiShi Mahjong; tek başına, sevdiğin biriyle yan yana veya kendi oluşturduğun tahtalarda oynayabileceğin sakin bir Mahjong taş bulmacasıdır.

BİRLİKTE OYNA
İki oyuncu bir telefonu, bir tahtayı ve bir tepsiyi paylaşır. Sırayla birer taş seçin ve tahtayı takım olarak temizleyin. Takım İşi bonusu için ortağının başlattığı çifti tamamla. Çevrimdışı çalışır ve hesap gerektirmez: çiftler, arkadaşlar, ebeveynler ve çocuklar, büyükanne ve torunlar için.

TAHTA STÜDYOSU
Kendi tahtanı oluştur: 10 şekilden birini, taş sayısını ve katman sayısını seç. Oynamadan önce oyunun çözücüsü tahtanın temizlenebileceğini doğrular. Her tahta kısa bir kod alır – LS-5VSW-11BK kodunu dene. Kendi kodunu bir arkadaşına gönder, birebir aynı tahtayı oynasın. Tahtalarım bölümünde 30'a kadar tahta sakla.

KANITLANMIŞ ADİL OYUN
600 seviyenin tamamı aynı çözücü ile kontrol edilmiştir. İpucu, çözücünün bulduğu bir çözümün sonraki hamlesini gösterir ve kontrol için zaman yetmediğinde bunu belirtir. Çözücü kalan taşların temizlenemeyeceğini kanıtlarsa oyun seni uyarır ve çözülebilir son noktaya dönmek ücretsizdir.

NASIL OYNANIR
Serbest bir taşa dokun (üzerinde başka taş olmayan ve sol ya da sağ tarafı açık olan) ve taş tepsiye gitsin. İki aynı taş temizlenir. Eşleşmeyen dört taş tepsiyi doldurur, bu yüzden seçme sıran önemlidir.

6 DÜNYADA 600 SEVİYE
Aurora Bahçesi, İnci Kıyısı, Kristal Noktürn, Yeşim Bambu Vadisi, Gün Batımı Lotus Sarayı ve Kırağı Işığı Köyü; ilerledikçe büyüyen katmanlı tahtalarla.

GÜNLÜK BULMACA
Her gün yeni bir tahta, herkes için aynı ve çevrimdışı oynanabilir. Son 30 gün arşivde kalır.

DÜNYANIN ÇİÇEK AÇMASINI İZLE
Her yeni seviye bir LiShi Işığı kazandırır. Her 5 Işık, LiShi Bloom'daki 60 keşiften birini açar.

RAHAT OYNANIŞ
• Zamanlayıcı, can veya enerji yok
• Büyük Taşlar, Yüksek Kontrast, Hareketi Azalt, Engelli Taşları Karart ve Arka Planı Yumuşat
• Ayarlanabilir ses; titreşim kapatılabilir
• Toplanacak 4 taş teması ve 3 taş arkası

Oyunda kazanılan altınlarla İpucu, Geri Al ve Karıştır alınır. İsteğe bağlı uygulama içi satın alımlar altın paketleri ve Reklamları Kaldır içerir; her seviye ödeme yapmadan bitirilebilir.

Türkçe, İngilizce, İbranice, Japonca, Korece, Almanca, Fransızca, İspanyolca, Brezilya Portekizcesi, Geleneksel Çince, Rusça, İtalyanca, Felemenkçe, Lehçe, Arapça, Endonezce, Tayca, Vietnamca, Hintçe ve İsveççe dillerinde mevcuttur.`,
    notes: ['World and option names match tr.json.'],
  },
  ar: {
    title: 'Arabic (ar)', locales: 'Google Play `ar` · Apple `Arabic`',
    name: 'LiShi ماهجونغ سوليتير',
    short: 'لعبة ماهجونغ سوليتير هادئة ببلاطات كبيرة. العب وحدك أو مع صديق أو صمم لوحتك.',
    subtitle: 'بلاطات كبيرة · 1-2 لاعب',
    promo: 'جديد: العبوا معًا – لاعبان، هاتف واحد، لوحة واحدة. واستوديو اللوحات – أنشئ لوحة، يثبت الحلّال إمكانية حلها، وشاركها برمز.',
    keywords: 'ماهجونغ,سوليتير,بلاط,ألغاز,هادئ,ذكي,أوفلاين,يومي',
    description: `LiShi Mahjong هي لعبة ألغاز بلاطات ماهجونغ هادئة يمكنك لعبها بمفردك، أو جنبًا إلى جنب مع من تحب، أو على لوحات تصممها بنفسك.

العبوا معًا
يتشارك لاعبان هاتفًا واحدًا ولوحة واحدة وصينية واحدة. تبادلا الأدوار، بلاطة واحدة لكل لاعب، وامسحا اللوحة كفريق. أكمل الزوج الذي بدأه شريكك للحصول على مكافأة التعاون. تعمل دون اتصال ودون حسابات: مصممة للأزواج والأصدقاء والآباء والأبناء والأجداد والأحفاد.

استوديو اللوحات
صمّم لوحتك الخاصة: اختر شكلًا من بين 10 أشكال، وعدد البلاطات والطبقات. قبل اللعب، يتحقق حلّال اللعبة من إمكانية إكمال اللوحة. تحصل كل لوحة على رمز قصير – جرّب LS-5VSW-11BK. أرسل رمزك لصديق وسيلعب نفس اللوحة تمامًا. احتفظ بما يصل إلى 30 لوحة في لوحاتي.

عدالة مُثبتة
جميع المستويات الـ 600 مفحوصة بنفس الحلّال. يُظهر التلميح الخطوة التالية من حل وجده الحلّال، ويخبرك عندما لم يكن هناك وقت للتحقق. وإذا أثبت الحلّال أن البلاطات المتبقية لا يمكن إكمالها، ينبهك بذلك، والعودة إلى آخر نقطة قابلة للحل مجانية.

طريقة اللعب
اضغط على بلاطة حرة (لا يوجد فوقها شيء وجانبها الأيمن أو الأيسر مفتوح) لتنتقل إلى الصينية. البلاطتان المتطابقتان تختفيان. أربع بلاطات غير متطابقة تملأ الصينية، لذا فإن الترتيب مهم.

600 مستوى في 6 عوالم
حديقة الشفق، ساحل اللؤلؤ، ليلة الكريستال، وادي الخيزران اليشمي، قصر لوتس الغروب، وقرية أضواء الصقيع، مع لوحات متعددة الطبقات تكبر مع تقدمك.

لغز يومي
لوحة جديدة كل يوم، موحدة للجميع وقابلة للعب دون اتصال. تبقى آخر 30 يومًا في الأرشيف.

شاهد عالمك يزهر
كل مستوى جديد يمنحك ضوء LiShi. كل 5 أضواء تكشف عن واحد من 60 اكتشافًا في LiShi Bloom.

لعب مريح
• بلا مؤقت أو أرواح أو طاقة
• بلاطات كبيرة، تباين عالٍ، تقليل الحركة، تعتيم البلاطات المحجوبة، وتليين الخلفية
• صوت قابل للتعديل مع إمكانية إيقاف الاهتزاز
• 4 تصاميم بلاط و3 خلفيات لجمعها

العملات التي تكسبها أثناء اللعب تشتري التلميحات والتراجع والخلط. تشمل المشتريات الاختيارية حزم العملات وإزالة الإعلانات؛ ويمكن إنهاء كل مستوى دون دفع.

متوفرة بالعربية، الإنجليزية، العبرية، اليابانية، الكورية، الألمانية، الفرنسية، الإسبانية، البرتغالية البرازيلية، الصينية التقليدية، الروسية، الإيطالية، الهولندية، البولندية، التركية، الإندونيسية، التايلاندية، الفيتنامية، الهندية، والسويدية.`,
    notes: ['World and option names match ar.json.'],
  },
  id: {
    title: 'Indonesian (id)', locales: 'Google Play `id` · Apple `Indonesian`',
    name: 'LiShi Mahjong Solitaire',
    short: 'Mahjong Solitaire tenang berubin besar. Main sendiri, berdua, atau buat papan.',
    subtitle: 'Ubin Zen · 1-2 Pemain',
    promo: 'Baru: Main Bersama – dua pemain, satu ponsel, satu papan. Studio Papan – buat papan, pemecah membuktikan bisa dibersihkan, bagikan lewat kode.',
    keywords: 'mahjong,solitaire,ubin,teka-teki,zen,otak,offline,besar,2 pemain,harian',
    description: `LiShi Mahjong adalah teka-teki ubin Mahjong yang tenang untuk dimainkan sendiri, berdampingan dengan orang tersayang, atau di papan yang kamu buat sendiri.

MAIN BERSAMA
Dua pemain berbagi satu ponsel, satu papan, dan satu baki. Main bergantian, satu ubin per giliran, dan bersihkan papan sebagai tim. Selesaikan pasangan yang dimulai rekanmu untuk bonus Kerja Sama. Bisa dimainkan offline tanpa akun: cocok untuk pasangan, teman, orang tua dan anak, kakek-nenek dan cucu.

STUDIO PAPAN
Buat papanmu sendiri: pilih salah satu dari 10 bentuk, jumlah ubin, dan jumlah lapisan. Sebelum bermain, pemecah game memastikan papan bisa diselesaikan. Setiap papan mendapat kode pendek – coba LS-5VSW-11BK. Kirim kodemu ke teman dan mereka memainkan papan yang sama persis. Simpan hingga 30 papan di Papanku.

ADIL DAN TERBUKTI
Semua 600 level diperiksa oleh pemecah yang sama. Petunjuk menampilkan langkah berikutnya dari solusi yang ditemukan pemecah, dan memberi tahu jika tidak ada waktu untuk memeriksa. Jika pemecah membuktikan ubin tersisa tidak bisa dibersihkan, game akan memberi tahu, dan kembali ke titik terakhir yang bisa diselesaikan gratis.

CARA BERMAIN
Ketuk ubin bebas (tidak ada di atasnya dan sisi kiri atau kanan terbuka) lalu masuk ke baki. Dua ubin identik menghilang. Empat ubin tanpa pasangan memenuhi baki, jadi urutan memilih sangat penting.

600 LEVEL DI 6 DUNIA
Taman Aurora, Pantai Mutiara, Nokturne Kristal, Lembah Bambu Giok, Istana Teratai Senja, dan Desa Cahaya Embun, dengan papan berlapis yang tumbuh sepanjang perjalanan.

TEKA-TEKI HARIAN
Papan baru setiap hari, sama untuk semua orang dan bisa dimainkan offline. 30 hari terakhir tersimpan di arsip.

LIHAT DUNIAMU MEKAR
Setiap level baru memberi satu Cahaya LiShi. Setiap 5 Cahaya membuka salah satu dari 60 penemuan di LiShi Bloom.

NYAMAN DIMAINKAN
• Tanpa pengatur waktu, nyawa, atau energi
• Ubin Besar, Kontras Tinggi, Kurangi Gerakan, Redupkan Ubin Terhalang, dan Lembutkan Latar Belakang
• Suara dapat diatur; getaran bisa dimatikan
• 4 tema ubin dan 3 belakang ubin untuk dikoleksi

Koin yang didapat saat bermain membeli Petunjuk, Urungkan, dan Acak. Pembelian dalam aplikasi bersifat opsional seperti paket koin dan Hapus Iklan; setiap level bisa diselesaikan tanpa membayar.

Tersedia dalam bahasa Indonesia, Inggris, Ibrani, Jepang, Korea, Jerman, Prancis, Spanyol, Portugis Brasil, Mandarin Tradisional, Rusia, Italia, Belanda, Polandia, Turki, Arab, Thailand, Vietnam, Hindi, dan Swedia.`,
    notes: ['World and option names match id.json.'],
  },
  th: {
    title: 'Thai (th)', locales: 'Google Play `th` · Apple `Thai`',
    name: 'LiShi ไพ่นกกระจอกโซลิแทร์',
    short: 'ไพ่นกกระจอกโซลิแทร์ไพ่ใหญ่ เล่นสบาย เล่นคนเดียว 2 คน หรือสร้างกระดานเอง',
    subtitle: 'จับคู่ไพ่ใหญ่ · 1-2 ผู้เล่น',
    promo: 'ใหม่: เล่นด้วยกัน – 2 คน 1 เครื่อง 1 กระดาน และสตูดิโอกระดาน – สร้างกระดาน ระบบตรวจสอบว่าเคลียร์ได้ แล้วแชร์เป็นรหัส',
    keywords: 'ไพ่นกกระจอก,โซลิแทร์,ปริศนา,จับคู่',
    description: `LiShi Mahjong คือเกมปริศนาจับคู่ไพ่นกกระจอกอันเงียบสงบ ที่คุณเล่นคนเดียว เล่นเคียงข้างคนที่คุณรัก หรือเล่นบนกระดานที่คุณสร้างเองได้

เล่นด้วยกัน
ผู้เล่นสองคนใช้โทรศัพท์เครื่องเดียว กระดานเดียว และถาดเดียว ผลัดกันเลือกคนละหนึ่งใบและช่วยกันเคลียร์กระดานเป็นทีม จับคู่ไพ่ที่คู่หูเลือกไว้เพื่อรับโบนัสทีมเวิร์ก เล่นแบบออฟไลน์ได้และไม่ต้องใช้บัญชี เหมาะสำหรับคู่รัก เพื่อน พ่อแม่กับลูก และปู่ย่าตายายกับหลาน

สตูดิโอกระดาน
สร้างกระดานของคุณเอง: เลือก 1 จาก 10 รูปร่าง กำหนดจำนวนไพ่และจำนวนชั้น ก่อนเริ่มเล่น ระบบตรวจสอบของเกมจะเช็กว่ากระดานสามารถเคลียร์ได้ ทุกกระดานจะได้รหัสสั้นๆ – ลอง LS-5VSW-11BK ส่งรหัสของคุณให้เพื่อนเพื่อเล่นกระดานเดียวกันเป๊ะๆ เก็บได้สูงสุด 30 กระดานในกระดานของฉัน

ยุติธรรมและพิสูจน์แล้ว
ทั้ง 600 ด่านผ่านการตรวจสอบจากระบบเดียวกัน คำใบ้จะแสดงตาเดินถัดไปจากวิธีแก้ที่ระบบพบ และจะบอกเมื่อไม่มีเวลาตรวจสอบล่วงหน้า หากระบบพิสูจน์ว่าไพ่ที่เหลือไม่สามารถเคลียร์ได้ เกมจะแจ้งให้ทราบ และการกลับไปยังจุดที่ยังแก้ได้ล่าสุดไม่เสียค่าใช้จ่าย

วิธีเล่น
แตะไพ่ที่ว่าง (ไม่มีไพ่วางทับด้านบน และด้านซ้ายหรือขวาว่าง) ไพ่จะลงไปในถาด ไพ่ที่เหมือนกันสองใบจะหายไป หากมีไพ่ไม่เข้าคู่ 4 ใบ ถาดจะเต็ม ดังนั้นลำดับการเลือกจึงสำคัญ

600 ด่านใน 6 โลก
สวนแสงเหนือ ชายฝั่งไข่มุก รัตติกาลคริสตัล หุบเขาไผ่หยก วังบัวสนธยา และหมู่บ้านแสงเหมันต์ พร้อมกระดานหลายชั้นที่ขยายใหญ่ขึ้นตามการเดินทาง

ปริศนารายวัน
กระดานใหม่ทุกวัน เหมือนกันสำหรับทุกคน และเล่นออฟไลน์ได้ เก็บย้อนหลัง 30 วันล่าสุดในคลัง

เฝ้าดูโลกของคุณเบ่งบาน
ทุกด่านใหม่จะได้รับแสง LiShi 1 ดวง ทุกๆ 5 แสงจะเผย 1 ใน 60 การค้นพบใน LiShi Bloom

เล่นสบายตา
• ไม่มีจับเวลา ชีวิต หรือพลังงาน
• ไพ่ขนาดใหญ่ คอนทราสต์สูง ลดการเคลื่อนไหว หรี่ไพ่ที่ถูกขวาง และทำให้พื้นหลังนุ่มนวลขึ้น
• ปรับเสียงได้ และปิดการสั่นได้
• ธีมไพ่ 4 แบบ และหลังไพ่ 3 แบบให้สะสม

เหรียญที่ได้รับจากการเล่นใช้แลกคำใบ้ ย้อนกลับ และสลับไพ่ การซื้อในแอปเป็นทางเลือก เช่น แพ็กเหรียญและลบโฆษณา ทุกด่านสามารถเล่นจบได้โดยไม่ต้องจ่ายเงิน

รองรับภาษาไทย อังกฤษ ฮีบรู ญี่ปุ่น เกาหลี เยอรมัน ฝรั่งเศส สเปน โปรตุเกส (บราซิล) จีนตัวเต็ม รัสเซีย อิตาลี ดัตช์ โปแลนด์ ตุรกี อาหรับ อินโดนีเซีย เวียดนาม ฮินดี และสวีเดน`,
    notes: ['World and option names match th.json.'],
  },
  vi: {
    title: 'Vietnamese (vi)', locales: 'Google Play `vi` · Apple `Vietnamese`',
    name: 'LiShi Mahjong Solitaire',
    short: 'Mạt chược Solitaire thư giãn với quân lớn. Chơi đơn, 2 người hoặc tự tạo bàn.',
    subtitle: 'Ghép Quân Zen · 1-2 Người',
    promo: 'Mới: Chơi cùng nhau – 2 người, 1 máy, 1 bàn cờ. Xưởng Bàn Cờ – tự tạo bàn, trình giải chứng minh có thể dọn sạch, chia sẻ bằng mã.',
    keywords: 'mạt chược,solitaire,ghép đôi,giải đố,zen,offline,2 người,hằng ngày',
    description: `LiShi Mahjong là trò chơi giải đố mạt chược thư thái để chơi một mình, chơi cùng người thân yêu hoặc trên những bàn cờ do chính bạn tạo ra.

CHƠI CÙNG NHAU
Hai người chơi dùng chung một điện thoại, một bàn cờ và một khay. Thay phiên nhau, mỗi người một quân và cùng nhau dọn sạch bàn cờ như một đội. Hoàn thành cặp mà bạn đồng hành đã bắt đầu để nhận thưởng Phối hợp. Hoạt động ngoại tuyến, không cần tài khoản: dành cho các cặp đôi, bạn bè, cha mẹ và con cái, ông bà và cháu.

XƯỞNG BÀN CỜ
Tự tạo bàn cờ: chọn 1 trong 10 hình dạng, số lượng quân bài và số tầng. Trước khi chơi, trình giải của trò chơi kiểm tra để chắc chắn bàn cờ có thể dọn sạch. Mỗi bàn có một mã ngắn – hãy thử LS-5VSW-11BK. Gửi mã của bạn cho bạn bè để họ chơi chính xác bàn cờ đó. Lưu tối đa 30 bàn trong Bàn của tôi.

CÔNG BẰNG VÀ ĐƯỢC KIỂM CHỨNG
Toàn bộ 600 màn chơi đều được kiểm tra bởi cùng một trình giải. Gợi ý hiển thị nước đi tiếp theo của lời giải mà trình giải tìm thấy và thông báo khi không đủ thời gian kiểm tra. Nếu trình giải chứng minh các quân còn lại không thể dọn sạch, trò chơi sẽ báo cho bạn và việc quay lại điểm gần nhất còn giải được hoàn toàn miễn phí.

CÁCH CHƠI
Chạm vào quân bài trống (không có quân đè lên và cạnh trái hoặc phải mở) để đưa vào khay. Hai quân giống hệt nhau sẽ biến mất. Bốn quân lẻ cặp sẽ làm đầy khay, vì vậy thứ tự chọn rất quan trọng.

600 MÀN CHƠI QUA 6 THẾ GIỚI
Khu Vườn Cực Quang, Bờ Biển Ngọc Trai, Dạ Khúc Pha Lê, Thung Lũng Trúc Ngọc, Cung Điện Sen Hoàng Hôn và Làng Ánh Sương, với các bàn nhiều tầng lớn dần theo hành trình.

CÂU ĐỐ HẰNG NGÀY
Mỗi ngày một bàn cờ mới, giống nhau cho mọi người và chơi được ngoại tuyến. 30 ngày gần nhất được lưu trong kho lưu trữ.

NGẮM THẾ GIỚI CỦA BẠN NỞ HOA
Mỗi màn mới mang về một Ánh sáng LiShi. Cứ 5 Ánh sáng sẽ hé lộ một trong 60 khám phá tại LiShi Bloom.

THOẢI MÁI KHI CHƠI
• Không giới hạn thời gian, mạng hay năng lượng
• Quân bài lớn, Tương phản cao, Giảm chuyển động, Làm mờ quân bị chặn và Làm dịu hình nền
• Tùy chỉnh âm thanh; có thể tắt rung
• 4 chủ đề quân bài và 3 mặt sau để sưu tầm

Xu kiếm được khi chơi dùng để mua Gợi ý, Hoàn tác và Xáo bài. Các gói mua trong ứng dụng như gói xu và Gỡ quảng cáo là tùy chọn; mọi màn chơi đều có thể hoàn thành mà không cần trả phí.

Hỗ trợ tiếng Việt, Anh, Do Thái, Nhật, Hàn, Đức, Pháp, Tây Ban Nha, Bồ Đào Nha (Brazil), Trung phồn thể, Nga, Ý, Hà Lan, Ba Lan, Thổ Nhĩ Kỳ, Ả Rập, Indonesia, Thái, Hindi và Thụy Điển.`,
    notes: ['World and option names match vi.json.'],
  },
  hi: {
    title: 'Hindi (hi)', locales: 'Google Play `hi-IN` · Apple `Hindi`',
    name: 'LiShi महजोंग सॉलिटेयर',
    short: 'बड़ी टाइलों वाला शांत महजोंग सॉलिटेयर। अकेले, 2 खिलाड़ी या खुद बोर्ड बनाएं।',
    subtitle: 'ज़ेन टाइल मिलान · 1-2 खिलाड़ी',
    promo: 'नया: साथ खेलें – दो खिलाड़ी, एक फोन, एक बोर्ड। और बोर्ड स्टूडियो – बोर्ड बनाएं, सॉल्वर साबित करे कि हल हो सकता है, कोड से साझा करें।',
    keywords: 'महजोंग,सॉलिटेयर,टाइल,पहेली,दिमाग',
    description: `LiShi Mahjong एक शांत महजोंग टाइल पहेली है जिसे आप अकेले, किसी प्रियजन के साथ, या अपने बनाए हुए बोर्ड पर खेल सकते हैं।

साथ खेलें
दो खिलाड़ी एक फोन, एक बोर्ड और एक ट्रे साझा करते हैं। बारी-बारी से एक-एक टाइल चुनें और टीम के रूप में बोर्ड साफ करें। टीम-अप बोनस के लिए अपने साथी की शुरू की हुई जोड़ी पूरी करें। बिना इंटरनेट और बिना किसी खाते के काम करता है: जोड़ों, दोस्तों, माता-पिता और बच्चों, दादा-दादी और पोते-पोतियों के लिए।

बोर्ड स्टूडियो
अपना खुद का बोर्ड बनाएं: 10 आकारों में से एक, टाइलों की संख्या और परतों की संख्या चुनें। खेलने से पहले, गेम का सॉल्वर जांचता है कि बोर्ड साफ हो सकता है। हर बोर्ड को एक छोटा कोड मिलता है – LS-5VSW-11BK आज़माएं। अपना कोड किसी मित्र को भेजें और वे बिल्कुल वही बोर्ड खेलेंगे। मेरे बोर्ड में 30 तक बोर्ड सहेजें।

प्रमाणित निष्पक्षता
सभी 600 स्तर उसी सॉल्वर से जांचे गए हैं। संकेत सॉल्वर द्वारा खोजे गए समाधान की अगली चाल दिखाता है, और जांचने का समय न होने पर बता देता है। यदि सॉल्वर साबित करता है कि बची हुई टाइलें साफ नहीं हो सकतीं, तो गेम आपको बताता है, और आखिरी हल होने वाले बिंदु पर वापस जाने में कोई खर्च नहीं आता।

कैसे खेलें
किसी खुली टाइल (जिसके ऊपर कुछ न हो और बायाँ या दायाँ किनारा खुला हो) पर टैप करें और वह ट्रे में चली जाएगी। दो एक जैसी टाइलें साफ हो जाती हैं। बिना जोड़ी की चार टाइलें ट्रे भर देती हैं, इसलिए चुनने का क्रम मायने रखता है।

6 दुनिया में 600 स्तर
ऑरोरा गार्डन, पर्ल कोस्ट, क्रिस्टल नॉक्टर्न, जेड बैंबू वैली, सनसेट लोटस पैलेस और फ्रॉस्टलाइट विलेज, परतदार बोर्ड के साथ जो आपकी यात्रा के साथ बढ़ते हैं।

एक दैनिक पहेली
हर दिन एक नया बोर्ड, सभी के लिए एक जैसा और ऑफलाइन खेलने योग्य। पिछले 30 दिन संग्रह में रहते हैं।

अपनी दुनिया को खिलते देखें
हर नया स्तर एक LiShi लाइट दिलाता है। हर 5 लाइट्स LiShi Bloom में 60 खोजों में से एक को उजागर करती हैं।

खेलने में आरामदायक
• कोई टाइमर, जीवन या ऊर्जा नहीं
• बड़ी टाइलें, उच्च कंट्रास्ट, मोशन कम करें, अवरुद्ध टाइलें धुंधली करें और बैकग्राउंड कोमल करें
• समायोज्य ध्वनि; कंपन बंद किया जा सकता है
• संग्रह करने के लिए 4 टाइल थीम और 3 पिछले भाग

खेल में कमाए गए सिक्कों से संकेत, पूर्ववत और फेरबदल खरीदे जाते हैं। वैकल्पिक इन-ऐप खरीदारी में सिक्का पैक और विज्ञापन हटाएं शामिल हैं; हर स्तर बिना भुगतान के पूरा किया जा सकता है।

हिंदी, अंग्रेज़ी, हिब्रू, जापानी, कोरियाई, जर्मन, फ्रेंच, स्पेनिश, ब्राज़ीलियाई पुर्तगाली, पारंपरिक चीनी, रूसी, इतालवी, डच, पोलिश, तुर्की, अरबी, इंडोनेशियाई, थाई, वियतनामी और स्वीडिश में उपलब्ध।`,
    notes: ['World and option names match hi.json.'],
  },
  sv: {
    title: 'Swedish (sv)', locales: 'Google Play `sv-SE` · Apple `Swedish`',
    name: 'LiShi Mahjong Solitaire',
    short: 'Lugnt Mahjong Solitaire med stora brickor. Spela solo, 2 spelare eller bygg.',
    subtitle: 'Zen Brickor · 1-2 Spelare',
    promo: 'Nytt: Spela tillsammans – två spelare, en telefon, ett bräde. Och Brädstudio – bygg ett bräde, vår lösare bevisar att det går att rensa, dela via kod.',
    keywords: 'mahjong,patiens,brickor,pussel,zen,hjärna,offline,stora,2 spelare,dagligt',
    description: `LiShi Mahjong är ett lugnt Mahjong-brickpussel som du kan spela på egen hand, sida vid sida med någon du tycker om, eller på bräden som du bygger själv.

SPELA TILLSAMMANS
Två spelare delar en telefon, ett bräde och ett fack. Turas om, en bricka var, och rensa brädet som ett lag. Slutför paret din partner påbörjade för en lagbonus. Fungerar offline och kräver inget konto: gjort för par, vänner, föräldrar och barn, mor- och farföräldrar och barnbarn.

BRÄDSTUDIO
Bygg ditt eget bräde: välj en av 10 former, hur många brickor och hur många lager. Innan ni spelar kontrollerar spelets lösare att brädet kan rensas. Varje bräde får en kort kod – prova LS-5VSW-11BK. Skicka din till en vän så spelar ni exakt samma bräde. Spara upp till 30 bräden i Mina bräden.

BEVISAT RÄTTVIST
Alla 600 nivåer är kontrollerade av samma lösare. En ledtråd visar nästa drag i en lösning som lösaren hittat, och säger till om tiden inte räckte för att kontrollera. Om lösaren bevisar att de återstående brickorna inte kan rensas meddelar spelet dig, och att gå tillbaka till senaste lösbara läge kostar ingenting.

SÅ SPELAR DU
Tryck på en fri bricka (inget ovanpå, och vänster eller höger sida öppen) så flyttas den till facket. Två likadana brickor försvinner. Fyra omatchade brickor fyller facket, så ordningen du väljer i spelar roll.

600 NIVÅER I 6 VÄRLDAR
Auroraträdgården, Pärlkusten, Kristallnokturn, Jadebambudalen, Solnedgångens lotuspalats och Frostljusbyn, med bräden i lager som växer under resan.

ETT DAGLIGT PUSSEL
Ett nytt bräde varje dag, samma för alla och spelbart offline. De senaste 30 dagarna finns kvar i arkivet.

SE DIN VÄRLD BLOMSTRA
Varje ny nivå ger ett LiShi-ljus. Var 5:e ljus avslöjar ett av 60 fynd i LiShi Bloom.

BEKVÄMT ATT SPELA
• Inga timers, liv eller energi
• Stora brickor, Hög kontrast, Minska rörelser, Tona ned blockerade brickor och Mjuka upp bakgrunden
• Justerbart ljud; vibration kan stängas av
• 4 brickteman och 3 brickbaksidor att samla

Mynt som tjänas i spelet köper Ledtrådar, Ångra och Blanda. Valfria köp i appen inkluderar myntpaket och Ta bort annonser; varje nivå kan klaras utan att betala.

Tillgängligt på svenska, engelska, hebreiska, japanska, koreanska, tyska, franska, spanska, brasiliansk portugisiska, traditionell kinesiska, ryska, italienska, nederländska, polska, turkiska, arabiska, indonesiska, thailändska, vietnamesiska och hindi.`,
    notes: ['World and option names match sv.json.'],
  },
};

// What's New for ${VERSION} (App Store "What's New", Google Play release notes: 500 characters).
const WHATS_NEW = {
  "en": "Version 1.1.11: A calmer, more relaxing Mahjong experience! The combo countdown timer is gone — play at your own pace with the new timer-free Harmony Flow. Jump straight into a rebuilt Level 1, enjoy gentler early levels, calmer visuals, and smooth progression with no time pressure.",
  "he": "גרסה 1.1.11: חוויית מהג'ונג רגועה ונעימה יותר! טיימר הקומבו הוסר — שחקו בקצב שלכם עם זרימת הרמוניה ללא לחץ זמן. מתחילים ישר בשלב 1 המחודש, עם שלבים ראשונים עדינים יותר, עיצוב רגוע והתקדמות חלקה בלי שום לחץ.",
  "ja": "バージョン1.1.11：もっと穏やかでリラックスできるマージャン体験へ！コンボのカウントダウンタイマーを廃止し、時間に追われない新しい「ハーモニーフロー」で自分のペースで遊べます。生まれ変わったステージ1からすぐに開始でき、序盤のステージもやさしく、落ち着いたデザインとスムーズな進行で時間のプレッシャーはありません。",
  "ko": "1.1.11 버전: 더 차분하고 편안한 마작을 만나보세요! 콤보 카운트다운 타이머가 사라지고 시간에 쫓기지 않는 새로운 '하모니 플로우'로 내 속도에 맞게 플레이할 수 있습니다. 새로워진 스테이지 1로 바로 시작하고, 더 부드러운 초반 스테이지와 차분한 비주얼, 시간 압박 없는 매끄러운 진행을 즐겨보세요.",
  "de": "Version 1.1.11: Ein ruhigeres, entspannteres Mahjong-Erlebnis! Der Combo-Countdown-Timer ist weg – spiele in deinem Tempo mit dem neuen zeitlosen Harmonie-Flow. Starte direkt in das neu gestaltete Level 1, genieße sanftere erste Level, ruhigere Optik und einen flüssigen Fortschritt ohne Zeitdruck.",
  "fr": "Version 1.1.11 : Une expérience Mahjong plus calme et plus détendue ! Le compte à rebours de combo a disparu — jouez à votre rythme avec le nouveau Flux d'harmonie sans minuterie. Lancez-vous directement dans le niveau 1 repensé, profitez de premiers niveaux plus doux, de visuels apaisés et d'une progression fluide, sans aucune pression du temps.",
  "es": "Versión 1.1.11: ¡Una experiencia de Mahjong más tranquila y relajante! El contador de combo ha desaparecido: juega a tu ritmo con el nuevo Flujo de Armonía sin temporizador. Empieza directamente en el nivel 1 renovado, disfruta de niveles iniciales más suaves, visuales más serenos y una progresión fluida sin presión de tiempo.",
  "pt-BR": "Versão 1.1.11: Uma experiência de Mahjong mais calma e relaxante! O cronômetro de combo acabou — jogue no seu ritmo com o novo Fluxo de Harmonia sem tempo. Comece direto no nível 1 reformulado, aproveite fases iniciais mais leves, visuais mais serenos e uma progressão suave, sem pressão de tempo.",
  "zh-Hant-TW": "1.1.11 版本更新：更平靜、更放鬆的麻將體驗！連擊倒數計時器已移除——以全新無計時的「和諧流」依照自己的步調遊玩。直接從重新打造的關卡 1 開始，享受更溫和的前期關卡、更沉穩的視覺風格，以及毫無時間壓力的流暢進度。",
  "ru": "Версия 1.1.11: более спокойный и расслабляющий маджонг! Таймер комбо убран — играйте в своём темпе с новым потоком гармонии без отсчёта времени. Начните сразу с обновлённого уровня 1, оцените более мягкие первые уровни, спокойную графику и плавное продвижение без давления времени.",
  "it": "Versione 1.1.11: un'esperienza di Mahjong più calma e rilassante! Il timer della combo è stato rimosso: gioca al tuo ritmo con il nuovo Flusso dell'Armonia senza tempo. Inizia subito dal livello 1 rinnovato, goditi livelli iniziali più morbidi, grafica più serena e una progressione fluida senza pressione di tempo.",
  "nl": "Versie 1.1.11: een rustigere, ontspannendere Mahjong-ervaring! De combo-afteltimer is weg — speel in je eigen tempo met de nieuwe Harmonieuze Stroom zonder klok. Begin direct in het vernieuwde level 1, geniet van zachtere eerste levels, rustigere visuals en een vlotte voortgang zonder tijdsdruk.",
  "pl": "Wersja 1.1.11: spokojniejszy i bardziej relaksujący Mahjong! Licznik czasu combo zniknął — graj we własnym tempie z nowym Przepływem Harmonii bez timera. Zacznij od razu od przebudowanego poziomu 1, ciesz się łagodniejszymi pierwszymi poziomami, spokojniejszą grafiką i płynnym postępem bez presji czasu.",
  "tr": "Sürüm 1.1.11: Daha sakin ve rahatlatıcı bir Mahjong deneyimi! Kombo geri sayım sayacı kaldırıldı — yeni süresiz Uyum Akışı ile kendi hızınızda oynayın. Yenilenen 1. seviyeye doğrudan başlayın, daha yumuşak ilk seviyelerin, dingin görsellerin ve zaman baskısı olmayan akıcı ilerlemenin keyfini çıkarın.",
  "ar": "الإصدار 1.1.11: تجربة ما جونغ أكثر هدوءاً واسترخاءً! تمت إزالة مؤقت العد التنازلي للكومبو — العب بوتيرتك الخاصة مع تدفق الانسجام الجديد بدون وقت. ابدأ مباشرة من المستوى 1 المُعاد تصميمه، واستمتع بمستويات أولى ألطف، ورسومات أهدأ، وتقدّم سلس بلا أي ضغط للوقت.",
  "id": "Versi 1.1.11: Pengalaman Mahjong yang lebih tenang dan santai! Timer hitung mundur combo telah dihapus — mainkan dengan tempo sendiri lewat Aliran Harmoni tanpa waktu. Langsung mulai dari Level 1 yang diperbarui, nikmati level awal yang lebih lembut, tampilan lebih tenang, dan progres lancar tanpa tekanan waktu.",
  "th": "เวอร์ชัน 1.1.11: ประสบการณ์ไพ่มาจองที่สงบและผ่อนคลายยิ่งขึ้น! เอาตัวจับเวลาคอมโบออกแล้ว — เล่นตามจังหวะของคุณเองกับโฟลว์ความกลมกลืนแบบไร้เวลา เริ่มเล่นด่าน 1 ที่สร้างใหม่ได้ทันที เพลิดเพลินกับด่านแรกๆ ที่นุ่มนวลขึ้น ภาพที่สงบขึ้น และความก้าวหน้าที่ลื่นไหลโดยไม่มีความกดดันเรื่องเวลา",
  "vi": "Phiên bản 1.1.11: Trải nghiệm Mahjong êm dịu và thư giãn hơn! Đã bỏ đồng hồ đếm ngược combo — hãy chơi theo nhịp độ của bạn với Dòng Hài Hòa không giới hạn thời gian. Bắt đầu ngay ở Màn 1 được làm mới, tận hưởng các màn đầu nhẹ nhàng hơn, hình ảnh dịu mắt và tiến trình mượt mà không áp lực thời gian.",
  "hi": "संस्करण 1.1.11: अधिक शांत और आरामदायक महजोंग अनुभव! कॉम्बो काउंटडाउन टाइमर हटा दिया गया है — बिना समय के नए हार्मनी फ़्लो के साथ अपनी गति से खेलें। नए सिरे से बने लेवल 1 से सीधे शुरू करें, आसान शुरुआती लेवल, शांत दृश्य और बिना समय के दबाव वाली सहज प्रगति का आनंद लें।",
  "sv": "Version 1.1.11: En lugnare och mer avslappnad Mahjong-upplevelse! Combo-nedräkningstimern är borta — spela i din egen takt med det nya Harmoniflödet utan tid. Hoppa direkt in i den ombyggda nivå 1, njut av mjukare första nivåer, lugnare grafik och smidig progression utan tidspress."
};

// Google Play release notes for ${VERSION} (≤500 characters).
const PLAY_NOTES = {
  "en": "Version 1.1.11: A calmer, more relaxing Mahjong experience! The combo countdown timer is gone — play at your own pace with the new timer-free Harmony Flow. Jump straight into a rebuilt Level 1, enjoy gentler early levels, calmer visuals, and smooth progression with no time pressure.",
  "he": "גרסה 1.1.11: חוויית מהג'ונג רגועה ונעימה יותר! טיימר הקומבו הוסר — שחקו בקצב שלכם עם זרימת הרמוניה ללא לחץ זמן. מתחילים ישר בשלב 1 המחודש, עם שלבים ראשונים עדינים יותר, עיצוב רגוע והתקדמות חלקה בלי שום לחץ.",
  "ja": "バージョン1.1.11：もっと穏やかでリラックスできるマージャン体験へ！コンボのカウントダウンタイマーを廃止し、時間に追われない新しい「ハーモニーフロー」で自分のペースで遊べます。生まれ変わったステージ1からすぐに開始でき、序盤のステージもやさしく、落ち着いたデザインとスムーズな進行で時間のプレッシャーはありません。",
  "ko": "1.1.11 버전: 더 차분하고 편안한 마작을 만나보세요! 콤보 카운트다운 타이머가 사라지고 시간에 쫓기지 않는 새로운 '하모니 플로우'로 내 속도에 맞게 플레이할 수 있습니다. 새로워진 스테이지 1로 바로 시작하고, 더 부드러운 초반 스테이지와 차분한 비주얼, 시간 압박 없는 매끄러운 진행을 즐겨보세요.",
  "de": "Version 1.1.11: Ein ruhigeres, entspannteres Mahjong-Erlebnis! Der Combo-Countdown-Timer ist weg – spiele in deinem Tempo mit dem neuen zeitlosen Harmonie-Flow. Starte direkt in das neu gestaltete Level 1, genieße sanftere erste Level, ruhigere Optik und einen flüssigen Fortschritt ohne Zeitdruck.",
  "fr": "Version 1.1.11 : Une expérience Mahjong plus calme et plus détendue ! Le compte à rebours de combo a disparu — jouez à votre rythme avec le nouveau Flux d'harmonie sans minuterie. Lancez-vous directement dans le niveau 1 repensé, profitez de premiers niveaux plus doux, de visuels apaisés et d'une progression fluide, sans aucune pression du temps.",
  "es": "Versión 1.1.11: ¡Una experiencia de Mahjong más tranquila y relajante! El contador de combo ha desaparecido: juega a tu ritmo con el nuevo Flujo de Armonía sin temporizador. Empieza directamente en el nivel 1 renovado, disfruta de niveles iniciales más suaves, visuales más serenos y una progresión fluida sin presión de tiempo.",
  "pt-BR": "Versão 1.1.11: Uma experiência de Mahjong mais calma e relaxante! O cronômetro de combo acabou — jogue no seu ritmo com o novo Fluxo de Harmonia sem tempo. Comece direto no nível 1 reformulado, aproveite fases iniciais mais leves, visuais mais serenos e uma progressão suave, sem pressão de tempo.",
  "zh-Hant-TW": "1.1.11 版本更新：更平靜、更放鬆的麻將體驗！連擊倒數計時器已移除——以全新無計時的「和諧流」依照自己的步調遊玩。直接從重新打造的關卡 1 開始，享受更溫和的前期關卡、更沉穩的視覺風格，以及毫無時間壓力的流暢進度。",
  "ru": "Версия 1.1.11: более спокойный и расслабляющий маджонг! Таймер комбо убран — играйте в своём темпе с новым потоком гармонии без отсчёта времени. Начните сразу с обновлённого уровня 1, оцените более мягкие первые уровни, спокойную графику и плавное продвижение без давления времени.",
  "it": "Versione 1.1.11: un'esperienza di Mahjong più calma e rilassante! Il timer della combo è stato rimosso: gioca al tuo ritmo con il nuovo Flusso dell'Armonia senza tempo. Inizia subito dal livello 1 rinnovato, goditi livelli iniziali più morbidi, grafica più serena e una progressione fluida senza pressione di tempo.",
  "nl": "Versie 1.1.11: een rustigere, ontspannendere Mahjong-ervaring! De combo-afteltimer is weg — speel in je eigen tempo met de nieuwe Harmonieuze Stroom zonder klok. Begin direct in het vernieuwde level 1, geniet van zachtere eerste levels, rustigere visuals en een vlotte voortgang zonder tijdsdruk.",
  "pl": "Wersja 1.1.11: spokojniejszy i bardziej relaksujący Mahjong! Licznik czasu combo zniknął — graj we własnym tempie z nowym Przepływem Harmonii bez timera. Zacznij od razu od przebudowanego poziomu 1, ciesz się łagodniejszymi pierwszymi poziomami, spokojniejszą grafiką i płynnym postępem bez presji czasu.",
  "tr": "Sürüm 1.1.11: Daha sakin ve rahatlatıcı bir Mahjong deneyimi! Kombo geri sayım sayacı kaldırıldı — yeni süresiz Uyum Akışı ile kendi hızınızda oynayın. Yenilenen 1. seviyeye doğrudan başlayın, daha yumuşak ilk seviyelerin, dingin görsellerin ve zaman baskısı olmayan akıcı ilerlemenin keyfini çıkarın.",
  "ar": "الإصدار 1.1.11: تجربة ما جونغ أكثر هدوءاً واسترخاءً! تمت إزالة مؤقت العد التنازلي للكومبو — العب بوتيرتك الخاصة مع تدفق الانسجام الجديد بدون وقت. ابدأ مباشرة من المستوى 1 المُعاد تصميمه، واستمتع بمستويات أولى ألطف، ورسومات أهدأ، وتقدّم سلس بلا أي ضغط للوقت.",
  "id": "Versi 1.1.11: Pengalaman Mahjong yang lebih tenang dan santai! Timer hitung mundur combo telah dihapus — mainkan dengan tempo sendiri lewat Aliran Harmoni tanpa waktu. Langsung mulai dari Level 1 yang diperbarui, nikmati level awal yang lebih lembut, tampilan lebih tenang, dan progres lancar tanpa tekanan waktu.",
  "th": "เวอร์ชัน 1.1.11: ประสบการณ์ไพ่มาจองที่สงบและผ่อนคลายยิ่งขึ้น! เอาตัวจับเวลาคอมโบออกแล้ว — เล่นตามจังหวะของคุณเองกับโฟลว์ความกลมกลืนแบบไร้เวลา เริ่มเล่นด่าน 1 ที่สร้างใหม่ได้ทันที เพลิดเพลินกับด่านแรกๆ ที่นุ่มนวลขึ้น ภาพที่สงบขึ้น และความก้าวหน้าที่ลื่นไหลโดยไม่มีความกดดันเรื่องเวลา",
  "vi": "Phiên bản 1.1.11: Trải nghiệm Mahjong êm dịu và thư giãn hơn! Đã bỏ đồng hồ đếm ngược combo — hãy chơi theo nhịp độ của bạn với Dòng Hài Hòa không giới hạn thời gian. Bắt đầu ngay ở Màn 1 được làm mới, tận hưởng các màn đầu nhẹ nhàng hơn, hình ảnh dịu mắt và tiến trình mượt mà không áp lực thời gian.",
  "hi": "संस्करण 1.1.11: अधिक शांत और आरामदायक महजोंग अनुभव! कॉम्बो काउंटडाउन टाइमर हटा दिया गया है — बिना समय के नए हार्मनी फ़्लो के साथ अपनी गति से खेलें। नए सिरे से बने लेवल 1 से सीधे शुरू करें, आसान शुरुआती लेवल, शांत दृश्य और बिना समय के दबाव वाली सहज प्रगति का आनंद लें।",
  "sv": "Version 1.1.11: En lugnare och mer avslappnad Mahjong-upplevelse! Combo-nedräkningstimern är borta — spela i din egen takt med det nya Harmoniflödet utan tid. Hoppa direkt in i den ombyggda nivå 1, njut av mjukare första nivåer, lugnare grafik och smidig progression utan tidspress."
};

const rows = [];
for (const [loc, t] of Object.entries(L)) {
  t.whatsNew = WHATS_NEW[loc];
  t.playNotes = PLAY_NOTES[loc];
  if (!t.playNotes || chars(t.playNotes) > 500) throw new Error(`${loc}: Play release notes missing or over 500`);
  if (!t.whatsNew) throw new Error(`${loc}: no What's New`);
  const f = {name: t.name, short: t.short, subtitle: t.subtitle, promo: t.promo, description: t.description, keywords: t.keywords, whatsNew: t.whatsNew};
  for (const k of Object.keys(LIMITS)) {
    const n = k === 'keywords' ? bytes(f[k]) : chars(f[k]);
    if (n > LIMITS[k]) throw new Error(`${loc}.${k} is ${n}/${LIMITS[k]}`);
  }
  if (/handcraft|designed by hand|30 discoveries|unlimited|always free|match-3/i.test(Object.values(f).join(' '))) throw new Error(`${loc}: forbidden claim`);
  const block = (s) => '```text\n' + s + '\n```';
  const md = `# LiShi Mahjong – Store listing: ${t.title}

> Version ${VERSION}. Generated by \`tools/store_listings/build_listings.js\` (edit the texts there, then rerun). Text inside each \`text\` block is the exact store text; counts in parentheses are script-computed (Unicode characters; Apple keywords in UTF-8 bytes). Non-English text is AI-translated: have a native speaker review it.

Suggested store locales: ${t.locales}.

## Google Play

### App name (${chars(t.name)}/30)
${block(t.name)}

### Short description (${chars(t.short)}/80)
${block(t.short)}

### Full description (${chars(t.description)}/4000)
${block(t.description)}

### Release notes ${VERSION} (${chars(t.playNotes)}/500)
${block(t.playNotes)}

## Apple App Store

### Name (${chars(t.name)}/30)
${block(t.name)}

### Subtitle (${chars(t.subtitle)}/30)
${block(t.subtitle)}

### Promotional text (${chars(t.promo)}/170)
${block(t.promo)}

### Description (${chars(t.description)}/4000)
${block(t.description)}

### Keywords (${bytes(t.keywords)}/100 bytes)
${block(t.keywords)}

### What's New in ${VERSION} (${chars(t.whatsNew)}/4000)
${block(t.whatsNew)}

## Notes for native reviewer

${t.notes.map((n) => '- ' + n).join('\n')}
`;
  fs.writeFileSync(path.join(OUT, `${loc}.md`), md);
  rows.push(`${loc}: short ${chars(t.short)}, subtitle ${chars(t.subtitle)}, promo ${chars(t.promo)}, desc ${chars(t.description)}, keywords ${bytes(t.keywords)}B, what's new ${chars(t.whatsNew)}`);
}
console.log(rows.join('\n'));
