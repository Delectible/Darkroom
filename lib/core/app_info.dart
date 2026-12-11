/// Version and revision history (shown in Help > About).
class AppInfo {
  const AppInfo._();

  static const name = 'Darkroom';
  static const version = '2.6.3';
  static const build = '1998.10.05';

  /// What changed in this build, in plain words: Google Play's "What's new"
  /// (tool/play/whats_new.py). Replace it every build.
  static const latest =
      'Developing notification: the time until the next print now reads in the text ("Next one ready in '
      '4 min"). Studio book: new pieces fill the first page with room, and pieces on a page step up and '
      'down instead of lining up. Party Roll screens turn sideways with the phone. '
      'Rearrange your book: hold a picture to move it, drop it on another to swap, or up to All pages to put it on '
      'any page. The Pro page is shorter and covers hosting Party Rolls.';

  /// Help > About: the main ideas of each version, a few words each.
  static const revisions = <(String, List<String>)>[
    (
      '2.6',
      [
        'Colour filter lens with a filter wheel',
        'Clearer film names',
        'Gentler, more natural grain',
        'Prints come out on time',
        'Smoother animations',
        'Party Roll out of preview',
      ],
    ),
    ('2.5', ['Groundwork for shooting together with friends']),
    (
      '2.4',
      [
        'Wide and Tele lens attachments',
        'Contact us: email, Instagram, rating',
        'Help and privacy on darkroomcamera.app',
        'Rarer, subtler film flaws',
        'Finer, truer film grain',
        'Favourites and corkboard filters',
        'Better Pinball, Solitaire and Bricks',
      ],
    ),
    (
      '2.3',
      [
        'The Studio: strips, collages, scrapbook pages and flip books',
        'A photo album of everything you make',
        'Photo Room in Darkroom 98',
        'A desktop in Darkroom 98',
        'Games folder and High Scores',
        'Instant shutter without flash',
        'Faster touch on iPhone',
        'The viewfinder fills its window',
      ],
    ),
    (
      '2.2',
      [
        'Lenses on every camera',
        'A special button on each camera',
        'Front camera flash',
        'New Film and Digital Settings',
        'Save to Photos automatically',
        'The viewfinder turns with the phone',
      ],
    ),
    (
      '2.1',
      [
        'Graphics that tune themselves',
        'Faster, gentler launch',
        'Viewfinders that shut',
        'Focusing circle on film',
      ],
    ),
    (
      '2.0',
      [
        'Public release',
        'Send feedback from the app',
        'Privacy policy in Settings',
        'How it works page',
        'Prints zoom off the board',
        'Honest digital viewfinders',
      ],
    ),
    (
      '1.9',
      [
        'New Pro films and cameras',
        'Real developing process',
        'Photos made of grain',
        'Super 8 grain and framing',
        'Faster developing',
        'Rename files in Darkroom 98',
        'Films behave like film in any light',
        'Epic 70 in real 70mm frames',
        'A cosy projector room',
        'Monitor settings and screen savers',
        'A smooth start',
      ],
    ),
    (
      '1.8',
      [
        'Camera skins, won in the games',
        'Tablet-friendly camera, full screen on Android',
        'App icon shortcuts',
      ],
    ),
    ('1.7', ['A roll a day free, Darkroom Pro for unlimited']),
    (
      '1.6',
      [
        'Live 3D cameras: labels stay on as they turn',
        'Film photos at full camera resolution',
        'Swinging straps, shake to clear the board',
        'Photoreal Super 8 reels',
        'Smooth fade when the phone turns',
        'Floppy Cam tuned to real photos',
        'Notices prints deleted from Photos',
        'CCD Compact tuned to real photos',
        'Camcorder tuned to real tapes, random dropouts',
        'Flip Phone tuned to real photos',
        'Win98 colour themes, Night mode',
      ],
    ),
    (
      '1.5',
      [
        'Photoreal 3D camera bodies, rendered in Blender',
        'Corkboard, projector and Darkroom 98 in landscape',
      ],
    ),
    (
      '1.4',
      [
        'Welcome tour, with your name on your prints',
        'Darkroom 98 slides in on a beige monitor',
        'Swipe right for the corkboard, left for Darkroom 98',
        'Photoreal 3D shutter buttons (or flat)',
        'Performance mode for older phones',
        'Watch prints develop up close',
        'Sound volume slider, haptics switch, crash reports',
        'Real phone battery on the digital cameras',
        'Tape-style sound for Super 8 and camcorder',
      ],
    ),
    (
      '1.3',
      [
        'Corkboard in a wooden frame, on real cork',
        'Instant film with notes on the border',
        'Super 8 projector with tape-deck keys',
        'Films retuned against real scans',
        'Toss the camera to swap film and digital',
        'Darkroom 98 games, sounds and a Shut Down',
        'Volume buttons take the picture',
        'On Google Play',
      ],
    ),
    (
      '1.2',
      [
        'Film looks with real grain and halation',
        'Super 8 movie camera and 1999 Floppy Cam',
        'Renamed from RetroCam to Darkroom',
      ],
    ),
    ('1.1', ['Fixed ruined prints and stuck videos', 'Faster viewfinder, new picker and icon']),
    ('1.0', ['First roll: film darkroom and corkboard, digital SD card']),
  ];
}
