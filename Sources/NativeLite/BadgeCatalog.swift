import Foundation

/// The home-pool exports use the same Android StockBadges renderer as the heatmap.
/// At heatmap tile sizes, the 192 px exports retain the complete circular artwork.
enum HeatmapBadgeArtwork {
    static func url(for symbol:String) -> URL? {
        let normalized=BadgeCatalog.normalized(symbol)
        return TokenArtworkCatalog.url(for:normalized) ??
            BadgeCatalog.aliases[normalized].flatMap { TokenArtworkCatalog.url(for:$0) } ??
            BadgeCatalog.bundled.url(for:normalized)
    }
}

/// Resolves bundled Android artwork in the same order as StockBadges and StockArtwork.
/// The alias and issuer tables are copied from Android StockArtwork.kt.
/// PNGs retain the original names and bytes from app/src/main/res/drawable-nodpi.
struct BadgeCatalog {
    let directory: URL
    private let files: Set<String>

    init(directory: URL) {
        self.directory = directory
        self.files = Set((try? FileManager.default.contentsOfDirectory(atPath:directory.path)) ?? [])
    }

    static let bundled = BadgeCatalog(directory:NativeResources.bundle.resourceURL!.appendingPathComponent("Badges"))

    static func normalized(_ symbol:String) -> String {
        symbol.trimmingCharacters(in:.whitespacesAndNewlines).uppercased()
    }

    static func resourceKey(_ symbol:String) -> String {
        normalized(symbol).lowercased().replacingOccurrences(of:"[^a-z0-9_]",with:"_",options:.regularExpression)
    }

    static let aliases:[String:String] = [
        "NIO":"HK09866",
        "GOOGL":"GOOG",
        "BRKB":"BRK.B",
        "BRK-B":"BRK.B",
        "BRK.A":"BRK.B",
        "BRKA":"BRK.B",
        "BRK-A":"BRK.B",
        "BFB":"BF.B",
        "BF-B":"BF.B",
        "BF.A":"BF.B",
        "BFA":"BF.B",
        "BF-A":"BF.B",
        "HONA":"HON",
        "VYLR":"CTVA",
        "BK":"BNY",
        "MMC":"MRSH",
        "FI":"FISV",
        "SQ":"XYZ",
        "PARA":"SKYD",
        "PSTG":"P",
        "EQR":"VMRK",
        "FB":"META",
    ]

    static let issuers:[String:String] = {
        let groups:[(String,String)] = [
            ("vanguard","VOO VTI VEA VUG VTV BND VXUS VGT VIG VWO VO BNDX VT VYM VB VCIT VEU VTEB VV VCSH VNQ VXF BSV BIV BLV VOOG VOOV VBR VBK MGK MGV VDE VFH VHT VIS VCR VDC VPU VAW VGK VPL VGSH VGIT VGLT VMBS VWOB VONE VONG VONV VTHR VOX VTIP VUSB VYMI VSS VNQI EDV VCLT VCRB"),
            ("ishares","IVV IEFA IEMG AGG SGOV IWF IJH IJR ITOT IWD EFA IWM IVW IWR IXUS MUB IAU TLT IUSB IVE IWB IBIT ETHA SLV SOXX IGV HYG LQD EMB USHY IEF SHY SHV MBB TIP EEM FXI MCHI QUAL MTUM USMV PFF ICLN EWJ EWZ EWY EWT EWG EWU ACWI IWO IWN IWP IWS DVY HDV SUB STIP IGSB IGIB OEF FLOT INDA EWC EWA EWH EWS EWW EZU IEV ITA IHI IYH IYW IYF IYE IYR IYT IGM IUSG IUSV IDEV ISTB IEI TLH GOVT AOR AOA AOM AOK"),
            ("spdr","SPY SPYM SPLG GLD GLDM XLK XLF XLV XLE XLI XLY XLP XLU XLC XLRE XLB BIL SPYG SPYV SPYD SPDW SPEM SPAB SPTL SPTI SPTS DIA MDY KRE KBE XBI XOP XRT XHB XME JNK SDY SLYG SLYV SPTM SPSB SPIB SPLB SRLN FEZ CWI SJNK TOTL XAR XSD"),
            ("invesco","QQQ QQQM RSP XLG SPMO SPLV PDBC PGX PRF SPHQ CGW PBW TAN PHO QTEC QQQJ BKLN VRP KBWB KBWY RPG RPV OMFL EQWL QQQE PFFV DBA DBB DBO UUP"),
            ("schwab","SCHD SCHX SCHF SCHG SCHB SCHA SCHV SCHM SCHE SCHZ SCHP SCHO SCHR SCHH SCHI SCHJ SCHQ SCHY FNDF FNDA FNDX FNDE FNDB FNDC"),
            ("jpmorgan","JEPI JEPQ JPST JMST JPIE JCPB JIRE JQUA JGRO BBJP BBIN BBEU BBCA BBUS BBMC BBSC JBND JGLO JMUB"),
            ("vaneck","SMH GDX GDXJ MOAT OIH REMX VNM BIZD HYD ANGL NLR ESPO MOO PPH HODL SMHX BBH DAPP AFK FLRN"),
            ("proshares","TQQQ SQQQ SSO SDS QLD QID UPRO SPXU UDOW SDOW UVXY SVXY VIXY NOBL BITO BITI UGL AGQ BOIL KOLD UCO SCO TBF TBT SH PSQ DOG RWM ROM USD"),
            ("direxion","SOXL SOXS TSLL TSLS TNA TZA LABU LABD FAS FAZ TECL TECS TMF TMV DPST DRV DRN YINN YANG CWEB DFEN GUSH DRIP SPXL SPXS NAIL WEBL NVDU NVDD PLTU MSFU AAPU AMZU GGLL METU MUU"),
            ("graniteshares","NVDL NVD CONL TSLR AAPB AMDL METL BABX MSFL PLTG BAR FBL NVDY YBIT"),
            ("fidelity","FBTC FETH FTEC FNCL FHLC FDIS FIDU FENY FSTA FUTY FCOM FMAT FREL FELC FELG FELV FDVV FBND ONEQ FBCG FQAL FVAL FDMO FDEV FIVA"),
            ("ark","ARKK ARKW ARKG ARKF ARKQ ARKX ARKB PRNT IZRL"),
            ("dimensional","DFAC DFAX DFAT DFUS DFIC DFIV DFAE DFEM DFAS DFSV DFCF DUHP DFSD DFUV DFIP DFNM DFGP DFIS"),
            ("capitalgroup","CGDV CGGR CGGO CGUS CGXU CGCP CGMS CGSM CGCB CGMU"),
            ("firsttrust","FDN FXL FVD FTSM FTCS FXD FXH FXG FXO FXR FXU CIBR SKYY QCLN GRID AIRR RDVY LMBS FTGC FIXD"),
            ("globalx","URA LIT BOTZ AIQ COPX PAVE QYLD XYLD RYLD DIV SDIV BUG CLOU FINX SIL DRIV HERO GNOM MLPA DTCR"),
            ("kraneshares","KWEB KBA KURE KARS KRBN KALL KMLM KTEC"),
            ("wisdomtree","DXJ DGRW USFR EPI DLN DES DON DEM HEDJ DHS WCLD DFJ XSOE"),
            ("grayscale","GBTC BTC ETHE ETH GDLC"),
            ("bitwise","BITB BITQ ETHW"),
            ("janus","JAAA JBBB JMBS VNLA JSI JMID"),
            ("avantis","AVUV AVDV AVEM AVUS AVLV AVDE AVSC AVES AVIG AVSF"),
            ("pacer","COWZ CALF ICOW GCOW PTLC PTNQ SRVR INDS PEXL"),
            ("dws","ASHR DBEF HYLB USSG SNPE XVV DBJP DBEU"),
            ("pimco","MINT BOND PYLD ZROZ LTPZ STPZ HYS MUNI"),
        ]
        var result:[String:String]=[:]
        for (issuer,tickers) in groups {
            for ticker in tickers.split(separator:" ") { result[String(ticker)]=issuer }
        }
        return result
    }()

    func url(for symbol:String) -> URL? {
        let normalized=Self.normalized(symbol)
        guard !normalized.isEmpty else { return nil }
        let candidates=[normalized,Self.aliases[normalized]].compactMap {$0}
        func find(_ name:String) -> URL? {
            let file=name+".png"
            return files.contains(file) ? directory.appendingPathComponent(file) : nil
        }
        // Match Android's compact orbital X for both SpaceX symbols.
        if normalized == "SPCX" || normalized == "SPACEX",
           let url=find("badge_spacex_mark") { return url }
        // TradingView's direct symbol takes precedence over its issuer mark.
        for candidate in candidates {
            if let url=find("tv_"+Self.resourceKey(candidate)) { return url }
        }
        if let issuer=Self.issuers[normalized], let url=find("tv_issuer_"+issuer) { return url }
        // Compact artwork precedes the stock and share alternatives.
        if let url=find("badge_"+Self.resourceKey(normalized)) { return url }
        for candidate in candidates {
            for prefix in ["stock_","share_"] {
                if let url=find(prefix+Self.resourceKey(candidate)) { return url }
            }
        }
        return nil
    }
}
