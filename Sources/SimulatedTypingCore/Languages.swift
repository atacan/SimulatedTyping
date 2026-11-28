extension LanguageProfile {
    /// The profiles that ship with the package. English comes first, so it is the one used
    /// when a text gives no evidence either way.
    public static let builtIn: [LanguageProfile] = [
        .english, .german, .french, .spanish, .italian, .portuguese, .dutch, .turkish,
    ]

    public static let english = LanguageProfile(
        code: "en",
        commonWords: [
            "a", "i", "the", "and", "of", "to", "in", "is", "it", "that", "for", "you", "on", "with",
            "as", "at", "be", "this", "have", "from", "or", "by", "not", "but", "are", "was", "we",
            "can", "an", "your", "all", "will", "if", "do", "my", "so", "me", "no", "up", "he", "she",
            "they", "had", "has", "one", "what", "out", "its", "there", "then", "them", "his", "her",
        ],
        misspellings: [
            "the": "teh", "and": "adn", "which": "wich", "their": "thier", "because": "becuase",
            "receive": "recieve", "received": "recieved", "believe": "beleive", "achieve": "acheive",
            "definitely": "definately", "separate": "seperate", "occurred": "occured",
            "until": "untill", "tomorrow": "tommorow", "necessary": "neccessary",
            "government": "goverment", "beginning": "begining", "really": "realy", "weird": "wierd",
            "friend": "freind", "different": "diffrent", "address": "adress", "calendar": "calender",
            "environment": "enviroment", "immediately": "immediatly", "experience": "experiance",
            "business": "buisness", "surprise": "suprise", "truly": "truely", "already": "allready",
            "across": "accross", "apparently": "apparantly", "argument": "arguement",
            "basically": "basicly", "colleague": "collegue", "completely": "completly",
            "disappear": "dissapear", "embarrass": "embarass", "familiar": "familar",
            "finally": "finaly", "foreign": "foriegn", "forty": "fourty", "forward": "foward",
            "grammar": "grammer", "happened": "happend", "interrupt": "interupt",
            "knowledge": "knowlege", "occasion": "ocassion", "piece": "peice",
            "possession": "posession", "preferred": "prefered", "remember": "rember",
            "successful": "succesful", "tongue": "tounge", "unfortunately": "unfortunatly",
            "usually": "usualy", "writing": "writting", "probably": "probly",
        ],
        rules: [
            .collapseDoubledLetter, .doubleConsonant, .dropDiacritic,
            .replace("ie", with: "ei"), .replace("ei", with: "ie"),
        ]
    )

    public static let german = LanguageProfile(
        code: "de",
        commonWords: [
            "der", "die", "das", "und", "ist", "in", "zu", "den", "nicht", "von", "sie", "mit",
            "sich", "des", "auf", "für", "ein", "eine", "ich", "es", "dem", "im", "an", "als", "auch",
            "er", "so", "dass", "wir", "wie", "aus", "bei", "hat", "war", "nach", "oder", "aber",
            "noch", "nur", "was", "wenn", "man", "um", "du", "am", "sind", "einen", "wird", "mich",
            "mir", "über", "kann", "ja", "zum", "zur", "einer", "haben",
        ],
        misspellings: [
            "standard": "standart", "wahrscheinlich": "warscheinlich", "ziemlich": "ziehmlich",
            "eigentlich": "eigendlich", "endgültig": "entgültig", "nämlich": "nähmlich",
            "widerspiegeln": "wiederspiegeln", "voraus": "vorraus", "rhythmus": "rythmus",
            "interessant": "interresant", "adresse": "addresse", "maschine": "maschiene",
            "paket": "packet", "lizenz": "lizens", "reparatur": "reperatur",
            "satellit": "sattelit", "sympathisch": "symphatisch", "tolerant": "tollerant",
            "definitiv": "definitif", "ungefähr": "ungefär", "spazieren": "spatzieren",
            "übrigens": "überigens", "allmählich": "allmälich", "galerie": "gallerie",
            "selig": "seelig", "ereignis": "ereigniss", "ergebnis": "ergebniss",
            "zeugnis": "zeugniss", "verzeichnis": "verzeichniss", "original": "orginal",
            "atmosphäre": "athmosphäre", "vielleicht": "vieleicht", "aggressiv": "agressiv",
        ],
        rules: [
            .collapseDoubledLetter, .doubleConsonant, .dropDiacritic, .replace("ß", with: "ss"),
            .replace("ie", with: "ei"), .replace("ei", with: "ie"),
        ],
        distinctiveCharacters: ["ß", "ä"]
    )

    public static let french = LanguageProfile(
        code: "fr",
        commonWords: [
            "le", "la", "les", "de", "des", "du", "un", "une", "et", "est", "en", "que", "qui",
            "dans", "pour", "pas", "ne", "ce", "il", "elle", "je", "tu", "nous", "vous", "ils", "on",
            "au", "aux", "sur", "se", "son", "sa", "ses", "plus", "par", "avec", "mais", "ou", "où",
            "si", "leur", "y", "tout", "être", "fait", "comme", "à", "a", "cette", "sont", "été",
            "très", "bien", "aussi", "c'est", "j'ai", "n'est", "qu'il", "d'un", "d'une", "qu'on",
            "s'il",
        ],
        misspellings: [
            "accueil": "acceuil", "parmi": "parmis", "malgré": "malgrès", "beaucoup": "beaucoups",
            "bizarre": "bizzare", "connexion": "connection", "dilemme": "dilemne",
            "langage": "language", "mourir": "mourrir", "courir": "courrir",
            "apparemment": "apparament", "évidemment": "évidament", "cauchemar": "cauchemard",
            "hasard": "hazard", "rythme": "rhytme", "cueillir": "ceuillir", "orgueil": "orgeuil",
            "adresse": "addresse", "appeler": "appeller", "intéressant": "interressant",
            "développement": "dévelopement", "magasin": "magazin", "enveloppe": "envelope",
            "galerie": "gallerie", "trafic": "traffic", "comité": "commité",
            "abréviation": "abbréviation", "agressif": "aggressif", "exercice": "exercise",
            "danse": "dance", "défense": "défence", "occurrence": "occurence",
        ],
        rules: [
            .dropDiacritic, .collapseDoubledLetter, .doubleConsonant, .replace("œ", with: "oe"),
        ],
        distinctiveCharacters: ["œ", "ù", "û", "î"]
    )

    public static let spanish = LanguageProfile(
        code: "es",
        commonWords: [
            "de", "la", "que", "el", "en", "y", "a", "los", "se", "del", "las", "un", "por", "con",
            "no", "una", "su", "para", "es", "al", "lo", "como", "más", "pero", "sus", "le", "ya",
            "o", "este", "sí", "porque", "esta", "entre", "cuando", "muy", "sin", "sobre", "también",
            "me", "hasta", "hay", "donde", "quien", "desde", "todo", "nos", "durante", "todos",
            "uno", "les", "ni", "yo", "mi", "tú", "te", "él", "eso", "qué", "está", "son", "fue", "ha",
        ],
        misspellings: [
            "través": "travez", "quizás": "quisas", "entonces": "entonses", "empezar": "empesar",
            "decisión": "desición", "ocasión": "ocación", "excelente": "exelente", "iba": "hiba",
            "hecho": "echo", "absorber": "absorver", "atravesar": "atravezar",
            "conciencia": "consiencia", "necesario": "nesesario", "necesitar": "nesecitar",
            "tuvo": "tubo", "estuvo": "estubo", "estaba": "estava", "hubo": "ubo",
            "gente": "jente", "dirigir": "dirijir", "recoger": "recojer", "escoger": "escojer",
            "extranjero": "estranjero", "exhibir": "exibir", "zanahoria": "zanaoria",
            "ahora": "aora", "comenzar": "comensar", "gracias": "grasias", "hizo": "hiso",
            "quiso": "quizo", "garaje": "garage", "viaje": "viage", "mensaje": "mensage",
            "espontáneo": "expontáneo", "prever": "preveer",
        ],
        rules: [.dropDiacritic],
        distinctiveCharacters: ["ñ"]
    )

    public static let italian = LanguageProfile(
        code: "it",
        commonWords: [
            "di", "e", "il", "la", "che", "è", "per", "un", "in", "non", "a", "una", "sono", "mi",
            "si", "ho", "lo", "ha", "le", "ma", "con", "ti", "cosa", "se", "io", "come", "da", "ci",
            "no", "questo", "qui", "hai", "del", "tu", "sei", "bene", "al", "più", "della", "gli",
            "i", "anche", "nel", "alla", "dei", "o", "quando", "era", "lui", "lei", "noi", "perché",
            "molto", "tutto", "questa", "c'è", "ed", "su",
        ],
        misspellings: [
            "perché": "perchè", "poiché": "poichè", "affinché": "affinchè", "né": "nè", "sé": "sè",
            "accelerare": "accellerare", "aeroporto": "aereoporto", "meteorologia": "metereologia",
            "proprio": "propio", "pressappoco": "pressapoco", "soprattutto": "sopratutto",
            "eccezionale": "eccezzionale", "eccezione": "eccezzione", "conoscenza": "conoscienza",
            "coscienza": "coscenza", "scienza": "scenza", "sufficiente": "sufficente",
            "efficiente": "efficente", "ingegnere": "ingeniere", "obiettivo": "obbiettivo",
            "appropriato": "appropiato", "purtroppo": "purtoppo", "interpretare": "interpetrare",
            "piuttosto": "piutosto", "davvero": "davero", "dappertutto": "dapertutto",
            "cosiddetto": "cosidetto", "ognuno": "ogniuno",
        ],
        rules: [.dropDiacritic, .collapseDoubledLetter, .doubleConsonant],
        distinctiveCharacters: ["ì", "ò"]
    )

    public static let portuguese = LanguageProfile(
        code: "pt",
        commonWords: [
            "de", "a", "o", "que", "e", "do", "da", "em", "um", "para", "é", "com", "não", "uma",
            "os", "no", "se", "na", "por", "mais", "as", "dos", "como", "mas", "foi", "ao", "ele",
            "das", "tem", "à", "seu", "sua", "ou", "ser", "quando", "muito", "há", "nos", "já",
            "está", "eu", "também", "só", "pelo", "pela", "até", "isso", "ela", "entre", "era",
            "depois", "sem", "mesmo", "aos", "ter", "seus", "quem", "nas", "me", "esse", "eles",
            "estão", "você", "tinha", "foram", "essa", "nem", "meu", "às", "minha",
        ],
        misspellings: [
            "exceção": "excessão", "através": "atravez", "talvez": "talves", "atrás": "atraz",
            "ansioso": "ancioso", "paralisar": "paralizar", "analisar": "analizar",
            "pesquisar": "pesquizar", "empecilho": "impecilho", "privilégio": "previlégio",
            "beneficente": "beneficiente", "mendigo": "mendingo", "mortadela": "mortandela",
            "sobrancelha": "sombrancelha", "cabeleireiro": "cabelereiro",
            "reivindicar": "reinvindicar", "meteorologia": "metereologia",
            "companhia": "compania", "bandeja": "bandeija", "caranguejo": "carangueijo",
            "prazeroso": "prazeiroso", "hesitar": "exitar", "exceto": "esceto",
            "obsessão": "obcessão", "ascensão": "ascenção", "extensão": "extenção",
            "pretensão": "pretenção", "compreensão": "compreenção", "viagem": "viajem",
            "gorjeta": "gorgeta", "jeito": "geito", "mexer": "mecher", "encher": "enxer",
        ],
        rules: [.dropDiacritic, .collapseDoubledLetter],
        distinctiveCharacters: ["ã", "õ"]
    )

    public static let dutch = LanguageProfile(
        code: "nl",
        commonWords: [
            "de", "het", "een", "van", "en", "in", "is", "dat", "op", "te", "zijn", "voor", "met",
            "die", "niet", "aan", "er", "om", "ook", "als", "dan", "maar", "bij", "of", "uit", "nog",
            "naar", "door", "over", "ze", "zich", "hij", "ik", "je", "we", "wat", "was", "heeft",
            "hebben", "worden", "wordt", "kan", "dit", "deze", "geen", "meer", "wel", "zo", "mijn",
            "hun", "zij", "werd", "tot", "al", "nu", "u", "had", "ben", "jij", "hoe", "waar", "moet",
        ],
        misspellings: [
            "sowieso": "zowiezo", "onmiddellijk": "onmiddelijk", "interessant": "interresant",
            "enigszins": "enigzins", "geenszins": "geenzins", "elektrisch": "electrisch",
            "barbecue": "barbeque", "burgemeester": "burgermeester",
            "dichtstbijzijnde": "dichtsbijzijnde", "eigenlijk": "eigelijk",
            "professioneel": "proffesioneel", "terecht": "terrecht", "uittreksel": "uitreksel",
            "verrassing": "verassing", "namelijk": "namenlijk", "parallel": "paralel",
            "comité": "commité", "direct": "dirrect", "enthousiast": "entousiast",
            "fascinerend": "facinerend", "precies": "presies", "pyjama": "pijama",
            "abonnement": "abonement", "millimeter": "milimeter",
            "nieuwsgierig": "nieuwschierig", "uitgebreid": "uitgebreidt", "gebeurd": "gebeurt",
            "accommodatie": "accomodatie", "apparaat": "aparaat",
        ],
        rules: [
            .collapseDoubledLetter, .doubleConsonant, .dropDiacritic,
            .replace("ij", with: "ei"), .replace("ei", with: "ij"),
        ]
    )

    public static let turkish = LanguageProfile(
        code: "tr",
        commonWords: [
            "bir", "ve", "bu", "da", "de", "için", "ile", "çok", "ne", "o", "ben", "sen", "biz",
            "siz", "onlar", "ama", "gibi", "daha", "en", "var", "yok", "mi", "mı", "mu", "mü", "ki",
            "değil", "her", "şey", "kadar", "sonra", "önce", "ya", "veya", "ise", "olarak", "olan",
            "beni", "bana", "seni", "sana", "onu", "ona", "şu", "evet", "hayır", "nasıl", "neden",
            "hem", "diye", "bile", "artık", "sadece", "çünkü", "iyi", "tamam", "zaman", "oldu",
            "bunu", "böyle",
        ],
        misspellings: [
            "herkes": "herkez", "yalnız": "yanlız", "yanlış": "yalnış", "şoför": "şöför",
            "kirpik": "kiprik", "kibrit": "kirbit", "eşofman": "eşortman",
            "sarımsak": "sarmısak", "tıraş": "traş", "orijinal": "orjinal", "meyve": "meyva",
            "sürpriz": "süpriz", "entelektüel": "entellektüel", "egzoz": "egsoz",
            "makine": "makina", "inisiyatif": "insiyatif", "kılavuz": "klavuz",
            "laboratuvar": "laboratuar", "mütevazı": "mütevazi", "pantolon": "pantalon",
            "poğaça": "poğça", "şarj": "şarz", "unvan": "ünvan", "ambulans": "ambülans",
            "antrenman": "antreman", "kravat": "kıravat", "kulüp": "klüp", "aferin": "aferim",
            "çünkü": "çünki", "değil": "deyil", "eğer": "eyer",
        ],
        rules: [.dropDiacritic, .replace("ı", with: "i")],
        distinctiveCharacters: ["ğ", "ı", "ş"]
    )
}
