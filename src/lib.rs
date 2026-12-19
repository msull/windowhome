//! Layouts use Accessibility coordinates (points, y grows downwards).
use serde::{Deserialize, Serialize};
use std::{collections::BTreeMap, fs, path::Path};

type Rect = [f64; 4];

#[derive(Deserialize)]
pub struct Request {
    screens: BTreeMap<String, Rect>,
    bundle: String,
    slot: u8,
    #[serde(default)]
    selection: Option<Selection>,
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Selection {
    Grid { display: String, cells: [u8; 4] },
    Move { display: String, cells: [u8; 4] },
    Frame(Rect),
}

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq)]
struct Place {
    display: String,
    fractions: Rect,
}

type Layouts = BTreeMap<String, BTreeMap<String, Place>>;

#[derive(Serialize, Debug)]
pub struct Reply {
    frame: Rect,
    saved: bool,
}

fn valid([x, y, w, h]: Rect) -> bool {
    (x + w).is_finite() && (y + h).is_finite() && w > 0. && h > 0.
}

fn capture(frame: Rect, screens: &BTreeMap<String, Rect>) -> Result<Place, String> {
    let [x, y, w, h] = frame;
    for (id, &[l, t, width, height]) in screens {
        if valid(frame) && x >= l && y >= t && x + w <= l + width && y + h <= t + height {
            return Ok(Place {
                display: id.clone(),
                fractions: [(x - l) / width, (y - t) / height, w / width, h / height],
            });
        }
    }
    Err("Window extends beyond a display’s usable area. Choose a grid instead.".into())
}

fn grid(display: String, [x, y, a, b]: [u8; 4]) -> Result<Place, String> {
    if x.max(a) >= 12 || y.max(b) >= 8 {
        return Err("Invalid cell".into());
    }
    Ok(Place {
        display,
        fractions: [
            f64::from(x.min(a)) / 12.,
            f64::from(y.min(b)) / 8.,
            f64::from(x.abs_diff(a) + 1) / 12.,
            f64::from(y.abs_diff(b) + 1) / 8.,
        ],
    })
}

fn profile_id(screens: &BTreeMap<String, Rect>) -> String {
    // UUIDs are sorted by BTreeMap. Positions and primary display may change.
    screens.keys().cloned().collect::<Vec<_>>().join(",")
}

fn slot_key(slot: u8, bundle: &str) -> Option<String> {
    match slot {
        0 if !bundle.is_empty() => Some(format!("app:{bundle}")),
        1..=5 => Some(format!("zone:{slot}")),
        _ => None,
    }
}

fn apply(layouts: &mut Layouts, request: Request) -> Result<Reply, String> {
    let Request {
        screens,
        bundle,
        slot,
        selection,
    } = request;
    if screens.is_empty()
        || screens
            .iter()
            .any(|(id, &f)| id.is_empty() || id.contains(',') || !valid(f))
    {
        return Err("Cannot identify displays".into());
    }
    if let Some(Selection::Move { display, cells }) = selection {
        let frame = resolve(&screens, &grid(display, cells)?)?;
        return Ok(Reply {
            frame,
            saved: false,
        });
    }
    let profile = profile_id(&screens);
    let key = slot_key(slot, &bundle).ok_or("Cannot identify app or zone")?;
    let saved = selection.is_some();
    let place = match selection {
        Some(Selection::Move { .. }) => unreachable!(),
        Some(Selection::Grid { display, cells }) => grid(display, cells)?,
        Some(Selection::Frame(frame)) => capture(frame, &screens)?,
        None => layouts
            .get(&profile)
            .and_then(|p| p.get(&key))
            .cloned()
            .ok_or("No placement saved here. Add Shift to the shortcut to set one.")?,
    };
    let frame = resolve(&screens, &place)?;
    if saved {
        layouts.entry(profile).or_default().insert(key, place);
    }
    Ok(Reply { frame, saved })
}

fn resolve(screens: &BTreeMap<String, Rect>, place: &Place) -> Result<Rect, String> {
    let &[l, t, w, h] = screens.get(&place.display).ok_or("Display unavailable")?;
    let [x, y, a, b] = place.fractions;
    if !valid(place.fractions) || x < 0. || y < 0. || x + a > 1.000001 || y + b > 1.000001 {
        return Err("Invalid saved placement".into());
    }
    let left = (x * w).round();
    let top = (y * h).round();
    let frame = [
        l + left,
        t + top,
        ((x + a) * w).round() - left,
        ((y + b) * h).round() - top,
    ];
    Ok(frame)
}

fn read_layouts(path: &Path) -> Result<Layouts, String> {
    match fs::read(path) {
        Ok(bytes) => {
            serde_json::from_slice(&bytes).map_err(|e| format!("Cannot read layouts: {e}"))
        }
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(Layouts::new()),
        Err(e) => Err(e.to_string()),
    }
}

#[derive(Serialize, Debug)]
struct Marker {
    display: String,
    slot: u8,
    frame: Rect,
}

fn preview(
    layouts: &Layouts,
    screens: &BTreeMap<String, Rect>,
    bundle: &str,
) -> Result<Vec<Marker>, String> {
    let mut markers = Vec::new();
    let Some(layout) = layouts.get(&profile_id(screens)) else {
        return Ok(markers);
    };
    for slot in 0..=5 {
        let Some(key) = slot_key(slot, bundle) else {
            continue;
        };
        if let Some(place) = layout.get(&key) {
            markers.push(Marker {
                display: place.display.clone(),
                slot,
                frame: resolve(screens, place)?,
            });
        }
    }
    Ok(markers)
}

pub fn handle(path: &Path, request: Request) -> Result<Reply, String> {
    // One-time moves work even if the layout file is inaccessible.
    if matches!(request.selection, Some(Selection::Move { .. })) {
        return apply(&mut Layouts::new(), request);
    }
    let mut layouts = read_layouts(path)?;
    let reply = apply(&mut layouts, request)?;
    if reply.saved {
        let tmp = path.with_extension("tmp");
        let bytes = serde_json::to_vec_pretty(&layouts).map_err(|e| e.to_string())?;
        fs::create_dir_all(path.parent().ok_or("Invalid storage path")?)
            .and_then(|()| fs::write(&tmp, bytes))
            .and_then(|()| fs::rename(tmp, path))
            .map_err(|e| format!("Cannot save layouts: {e}"))?;
    }
    Ok(reply)
}

#[cfg(test)]
mod tests {
    use super::*;
    fn req(slot: u8) -> Request {
        Request {
            slot,
            bundle: "editor".into(),
            screens: BTreeMap::from([
                ("top".into(), [-600., -800., 1200., 800.]),
                ("main".into(), [0., 30., 1440., 870.]),
            ]),
            selection: None,
        }
    }
    fn set(slot: u8) -> Request {
        Request {
            selection: Some(Selection::Grid {
                display: "top".into(),
                cells: [11, 7, 6, 0],
            }),
            ..req(slot)
        }
    }
    #[test]
    fn move_once_does_not_need_storage_or_app_identity() {
        let mut request = req(0);
        request.bundle.clear();
        request.selection = Some(Selection::Move {
            display: "top".into(),
            cells: [11, 7, 6, 0],
        });
        let reply = handle(Path::new("."), request).unwrap();
        assert!(!reply.saved);
        assert_eq!(reply.frame, [0., -800., 600., 800.]);
    }
    #[test]
    fn reverse_selection_above_primary() {
        assert_eq!(
            apply(&mut Layouts::new(), set(0)).unwrap().frame,
            [0., -800., 600., 800.]
        );
    }
    #[test]
    fn one_home_per_setup() {
        let mut db = Layouts::new();
        apply(&mut db, set(0)).unwrap();
        let mut single = req(0);
        single.screens.remove("top");
        assert!(apply(&mut db, single).is_err());
        let mut solo = req(0);
        solo.screens.remove("top");
        solo.selection = Some(Selection::Frame([50., 60., 500., 400.]));
        apply(&mut db, solo).unwrap();
        let mut back = req(0);
        back.screens.insert("top".into(), [1440., 0., 2400., 1600.]);
        assert_eq!(
            apply(&mut db, back).unwrap().frame,
            [2640., 0., 1200., 1600.]
        );
    }
    #[test]
    fn shared_zone_preserves_private_home() {
        let mut db = Layouts::new();
        apply(&mut db, set(0)).unwrap();
        let mut zone = req(1);
        zone.selection = Some(Selection::Frame([5., 40., 600., 600.]));
        apply(&mut db, zone).unwrap();
        let other = |slot| Request {
            bundle: "browser".into(),
            ..req(slot)
        };
        assert!(apply(&mut db, other(0)).is_err());
        assert_eq!(
            apply(&mut db, other(1)).unwrap().frame,
            [5., 40., 600., 600.]
        );
        assert_eq!(
            apply(&mut db, req(0)).unwrap().frame,
            [0., -800., 600., 800.]
        );
    }
    #[test]
    fn preview_follows_app_and_display_set() {
        let mut db = Layouts::new();
        apply(&mut db, set(0)).unwrap();
        apply(&mut db, set(5)).unwrap();
        let mut zone = req(2);
        zone.selection = Some(Selection::Frame([5., 40., 600., 600.]));
        apply(&mut db, zone).unwrap();
        let mut screens = req(0).screens;
        let markers = preview(&db, &screens, "editor").unwrap();
        assert_eq!(
            markers.iter().map(|m| m.slot).collect::<Vec<_>>(),
            [0, 2, 5]
        );
        assert_eq!(markers[0].display, "top");
        assert_eq!(markers[0].frame, markers[2].frame);
        assert_eq!(markers[1].frame, [5., 40., 600., 600.]);
        for app in ["browser", ""] {
            assert_eq!(preview(&db, &screens, app).unwrap().len(), 2);
        }
        screens.remove("top");
        assert!(preview(&db, &screens, "editor").unwrap().is_empty());
    }

    #[test]
    fn disk_roundtrip_and_corrupt_file() {
        let dir = std::env::temp_dir().join(format!("windowhome-test-{}", std::process::id()));
        fs::create_dir(&dir).unwrap();
        let path = dir.join("layouts.json");
        handle(&path, set(0)).unwrap();
        assert_eq!(
            handle(&path, req(0)).unwrap().frame,
            [0., -800., 600., 800.]
        );
        fs::write(&path, "bad").unwrap();
        assert!(handle(&path, set(0)).is_err());
        assert_eq!(fs::read_to_string(&path).unwrap(), "bad");
        fs::remove_dir_all(dir).unwrap();
    }
}

#[allow(unsafe_code)]
mod bridge {
    use super::*;
    use std::ffi::{CStr, CString, c_char};
    #[derive(Deserialize)]
    #[serde(untagged)]
    enum Command {
        Preview {
            preview: String,
            screens: BTreeMap<String, Rect>,
        },
        Placement(Request),
    }

    // The app passes two non-null, NUL-terminated UTF-8 strings, valid for this call.
    #[unsafe(no_mangle)]
    unsafe extern "C" fn wh_run(path: *const c_char, input: *const c_char) -> *mut c_char {
        let (path, input) = unsafe { (CStr::from_ptr(path), CStr::from_ptr(input)) };
        let result = path.to_str().map_err(|e| e.to_string()).and_then(|path| {
            let req = serde_json::from_slice(input.to_bytes()).map_err(|e| e.to_string())?;
            let path = Path::new(path);
            match req {
                Command::Preview {
                    preview: bundle,
                    screens,
                } => Ok(
                    serde_json::json!({"markers":preview(&read_layouts(path)?,&screens,&bundle)?}),
                ),
                Command::Placement(request) => {
                    handle(path, request).map(|reply| serde_json::json!(reply))
                }
            }
        });
        let json = match result {
            Ok(reply) => reply,
            Err(error) => serde_json::json!({"error":error}),
        };
        CString::new(json.to_string()).unwrap().into_raw()
    }
    #[unsafe(no_mangle)]
    unsafe extern "C" fn wh_free(ptr: *mut c_char) {
        // Swift returns each wh_run result exactly once.
        drop(unsafe { CString::from_raw(ptr) });
    }
}
