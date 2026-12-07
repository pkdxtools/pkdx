///|
/// Reflect / Light Screen / Aurora Veil on the defender side.
/// The damage multiplier (1/2 in singles, 2/3 in doubles) is applied in the
/// engine's final-mod chain, after ability/item final modifiers. Critical
/// hits, screen-piercing moves (`screen_pierce`), and すりぬけ skip the
/// reduction independently. かたやぶり系は壁を無視しない。
pub(all) enum Wall {
  NoWall
  Reflect
  LightScreen
  AuroraVeil
} derive(Debug, Eq)

///|
pub extend Wall with Debug::{to_repr}

///|
pub extend Wall with Eq::{not_equal, equal}

///|
/// CLI parser. Accepts empty string or a handful of canonical spellings.
/// Unknown values return NoWall (callers check before propagating to
/// CacheKeyInput if strict validation is needed).
pub fn wall_from_str(s : String) -> Wall {
  match s {
    "" | "none" | "no-wall" => NoWall
    "reflect" | "リフレクター" => Reflect
    "light-screen" | "light_screen" | "ひかりのかべ" => LightScreen
    "aurora-veil" | "aurora_veil" | "オーロラベール" => AuroraVeil
    _ => NoWall
  }
}

///|
pub let all_walls : Array[Wall] = [Reflect, LightScreen, AuroraVeil]

///|
pub fn Wall::to_jp(self : Wall) -> String {
  match self {
    NoWall => ""
    Reflect => "リフレクター"
    LightScreen => "ひかりのかべ"
    AuroraVeil => "オーロラベール"
  }
}
