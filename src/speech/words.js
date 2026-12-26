const list = (s) => new Set(s.trim().split(/\s+/));

export const FILLERS = list("um umm ummm uhm uh uhh uhhh er erm mm mmm අ ම් ම්ම්");

// Sinhala doubles words to change their meaning ("ටික ටික", little by little), so a pair only counts as a repeat for these.
export const SINHALA_SAID_ONCE = list("මම මං මට මගේ අපි අපේ අපිට ඔයා ඔයාට එයා එයාට ඒක මේක ඒ මේ");

// Said twice on purpose often enough that removing one would change the meaning.
export const DOUBLED_ON_PURPOSE = list("very really no yes yeah bye ha blah knock many much long far");
export const PHRASES_DOUBLED_ON_PURPOSE = new Set(["thank you", "come on", "on and", "and on", "over and", "and over", "again and", "and again", "more and", "and more", "and so on"]);
export const HYPHENATED_ON_PURPOSE = list("bye-bye no-no so-so yo-yo win-win go-go ha-ha tut-tut pom-pom cha-cha can-can choo-choo night-night hush-hush chop-chop knock-knock pooh-pooh");
// "St Stephen" and "Dr Drew" are not repeated sounds.
export const TITLES = list("st dr");
export const PREFIXES = list("re co pre de non un in ex bi tri pro anti multi semi sub up on off by");

export const NUMBERS = list("zero oh one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty thirty forty fifty sixty seventy eighty ninety hundred thousand million double triple");

// Words that never finish a sentence, so "the. The" is one thought broken by a pause.
export const NEVER_LAST = list("the a an and but or my our your their its because if i we they he she of from every");

// Words that can end one clause and start the next: "if you want it, it is there".
export const CLAUSE_EDGES = list("it that this you him her them there here is are was were do does did have has had now then one up down on in so go me");
export const SUBORDINATORS = list("if when whenever what whatever where wherever who whoever whom which why how since as after before once while although though unless until");

// Real words of up to four letters. A short piece that is not here, and that starts the next word, is a repeated sound.
export const SHORT_WORDS = list(`
a i an am as at ax be by do go ha he hi if in is it me my no of oh ok on or ox so to up us we ad ah pa ma ed al ai tv uk eu id pc pm vs mr ms
the and any are all ago age aid aim air act add ask ate art arm ant ape app apt arc ash bad bag ban bar bat bay bed bee beg bet bid big bin bit bow box boy bud bug bum bun bus but buy bye
cab can cap car cat cop cow cry cub cue cup cut dad dam day den dew did die dig dim dip doc doe dog don dot dry due dug dye ear eat egg ego elf end era eve eye fan far fat fax fed fee few fig fin fit fix flu fly foe fog for fox fry fun fur
gap gas gay gel gem get gig god got gum gun gut guy gym had ham has hat hay hen her hey hid him hip his hit hop hot how hub hug hum hut ice icy ill ink inn ion its ivy jam jar jaw jet job jog joy jug keg key kid kin kit lab lad lag lap law lay led leg let lid lie lip lit log lot low
mad man map mat may men met mix mob mom mop mud mug mum nap net new nil nod nor not now nun nut oak odd off oil old one opt our out owe owl own pad pal pan par pat paw pay pea peg pen per pet pie pig pin pit pop pot pro pub put rag ram ran rap rat raw ray red rep rib rid rim rip rob rod rot row rub rug rum run rut sad sat saw say sea see set sew sex she shy sin sip sir sis sit six ski sky sly son spa spy sub sue sum sun
tab tag tan tap tar tax tea ten the thy tie tin tip toe ton too top toy try tub tug two use van vet via vow war was wax way web wed wet who why wig win wit won wow yes yet you zip zoo
able also area army away baby back bail bake ball band bank bare bark barn base bath bead beam bean bear beat been beer bell belt bend bent best bias bike bill bind bird bite blew blog blow blue blur boat body boil bold bolt bomb bond bone book boom boot bore born boss both bowl brag bulk bull bump burn bury bush busy buzz
cafe cage cake calf call calm came camp cane cape card care cart case cash cast cave cell chat chef chew chin chip chop cite city clap claw clay clip club clue coal coat code coin cold come cook cool cope copy cord core cork corn cost cosy coup cove crab crew crop crow cube cult cure curl cute
dare dark data date dawn days dead deaf deal dear debt deck deed deep deer demo deny desk dial dice died diet dirt disc dish disk dive dock does dome done doom door dose down drag draw drew drip drop drug drum dual duck duel dull dumb dump dust duty each earn ease east easy echo edge edit else emit envy epic even ever evil exam exit
face fact fade fail fair fake fall fame farm fast fate fear feed feel feet fell felt file fill film find fine fire firm fish fist five flag flat flaw fled flew flex flip flow foam fold folk fond font food fool foot fork form fort foul four free from fuel full fund fury fuse gain game gang gate gave gaze gear gene gift girl give glad glow glue goal goat goes gold golf gone good gown grab gray grew grey grid grim grin grip grow gulf guru
hair half hall halt hand hang hard harm hate have hawk head heal heap hear heat heel held hell help herb herd here hero hide high hike hill hint hire hold hole holy home hood hook hope horn host hour huge hung hunt hurt icon idea idle inch into iron item jail jazz jean joke jump june july junk jury just keen keep kept kick kids kill kind king kiss kite knee knew knit knob knot know
lace lack lady laid lake lamb lame lamp land lane last late lava lawn lazy lead leaf leak lean leap left lend lens less liar lies life lift like limb lime limp line link lion lips list live load loaf loan lock logo long look loop lord lose loss lost lots loud love luck lump lung made mail main make male mall many mark mask mass math meal mean meat meet melt memo menu mere mess mild mile milk mill mind mine mint miss mist mode mood moon more most move much must myth
nail name navy near neat neck need nest news next nice nine node none noon nose note okay once only onto open oral oven over pace pack page paid pain pair pale palm park part pass past path peak pear peel peer pick pier pile pill pine pink pint pipe plan play plea plot plug plus poem poet pole poll pond pony pool poor pope pork port pose post pour pray prep prey pull pump punk pure push quit quiz
race rack rage raid rail rain rank rare rate read real rear rely rent rest rice rich ride ring riot rise risk road roar robe rock role roll roof room root rope rose rude ruin rule rush safe said sail sake sale salt same sand sang save scan scar seal seat seed seek seem seen self sell send sent sept shed ship shoe shop shot show shut sick side sigh sign silk sing sink site size skin skip slam slap slid slim slip slot slow snap snow soap sock soda sofa soft soil sold sole solo some song soon sore sort soul soup sour spin spot star stay stem step stir stop such suit sung sure surf swap swim
tail take tale talk tall tank tape task taxi team tear tech teen tell tend tent term test text than that them then they thin this thus tide tidy tied tile till time tiny tire toll tone took tool tour town trap tray tree trek trim trio trip true tube tune turn twin type ugly undo unit upon urge used user vary vast verb very vice view visa void vote wage wait wake walk wall want ward warm warn wash wave weak wear week well went were west what when whom wide wife wild will wind wine wing wipe wire wise wish with wolf wood wool word wore work worn wrap yard yeah year yell yoga your zero zone
pi xi mu nu chi phi psi rho tau eta beta zeta bio geo duo neo emo koi pho hue rue pea vie hoe toe woe nah meh yep mic git app sql api css npm url
al ed jo bo ty mo di vi lu cy li wu yu abe ada amy ana ann bea ben cal dan eli eva guy ian ida jan jen jim joe jon kay ken kim lea lee len leo les liz lou mae max may meg mel mia ned pam pat ray rob rod ron roy sam ted tim tom val will zoe
i'm i'd i'll i've he's he'd it's we'd we're she's isn't don't can't won't let's`);
