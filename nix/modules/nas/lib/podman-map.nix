#? uid/gid maps of a podman app: the special ids of the container go to the app account and the
#? host groups, every other id of 0..65535 goes to a private range of subordinate ids
{ lib }:
let
  size = 65536;

  #? the whole container range split around the special ids: [{ c = container id; h = host id; n = length; }]
  mkMap =
    base: specials:
    let
      sorted = lib.sort (a: b: a.c < b.c) specials;
      gap =
        from: to:
        lib.optional (to > from) {
          c = from;
          h = base + from;
          n = to - from;
        };
      walked =
        lib.foldl'
          (acc: s: {
            next = s.c + 1;
            out = acc.out ++ gap acc.next s.c ++ [ (s // { n = 1; }) ];
          })
          {
            next = 0;
            out = [ ];
          }
          sorted;
    in
    walked.out ++ gap walked.next size;
in
{
  #? base of the subordinate range: above every app account and system group, one range per (zone, ip)
  subBase = zoneBase: ip: 1000000 + size * (zoneBase + ip);

  inherit mkMap;

  #? --uidmap/--gidmap arguments
  mapArgs = flag: map (m: "--${flag}=${toString m.c}:${toString m.h}:${toString m.n}");
}
