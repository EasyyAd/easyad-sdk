// Lecteurs vidéo. Le SDK n'en impose aucun : vous passez le vôtre à <EasyAdProvider video={…}>.
// Un lecteur est un composant qui reçoit { uri, start, end, muted, paused, contain, style, onReady, onEnd, onError }.
import React, { useEffect, useRef } from 'react';

const h = React.createElement;

/** Avec react-native-video : import Video from 'react-native-video'; video={reactNativeVideo(Video)} */
export function reactNativeVideo(Video) {
  return function EasyAdVideo({ uri, start, end, muted, paused, contain, style, onReady, onEnd, onError }) {
    const ref = useRef(null);
    const ended = useRef(false);
    const finish = () => { if (!ended.current) { ended.current = true; onEnd?.(); } };
    return h(Video, {
      ref, source: { uri }, muted, paused: paused || ended.current, repeat: false, controls: false,
      resizeMode: contain ? 'contain' : 'cover', style, playInBackground: false, ignoreSilentSwitch: 'obey',
      onLoad: () => { if (start) ref.current?.seek?.(start); onReady?.(); },
      onProgress: (p) => { if (end != null && p?.currentTime >= end) finish(); },
      onEnd: finish, onError: () => onError?.(),
    });
  };
}

/** Avec expo-video : import { VideoView, useVideoPlayer } from 'expo-video'; video={expoVideo({ VideoView, useVideoPlayer })} */
export function expoVideo({ VideoView, useVideoPlayer }) {
  return function EasyAdVideo({ uri, start, end, muted, paused, contain, style, onReady, onEnd, onError }) {
    const cb = useRef({});
    cb.current = { onReady, onEnd, onError };
    const ended = useRef(false);
    const player = useVideoPlayer(uri, (p) => { p.loop = false; p.muted = muted; p.timeUpdateEventInterval = 0.25; if (start) p.currentTime = start; });
    useEffect(() => {
      const finish = () => { if (!ended.current) { ended.current = true; player.pause(); cb.current.onEnd?.(); } };
      const subs = [
        player.addListener('statusChange', ({ status }) => { if (status === 'readyToPlay') cb.current.onReady?.(); if (status === 'error') cb.current.onError?.(); }),
        player.addListener('playToEnd', finish),
        player.addListener('timeUpdate', ({ currentTime }) => { if (end != null && currentTime >= end) finish(); }),
      ];
      if (player.status === 'readyToPlay') cb.current.onReady?.();
      return () => subs.forEach((x) => x.remove());
    }, [player, end]);
    useEffect(() => { player.muted = muted; }, [player, muted]);
    useEffect(() => { if (paused || ended.current) player.pause(); else player.play(); }, [player, paused]);
    return h(VideoView, { player, style, nativeControls: false, contentFit: contain ? 'contain' : 'cover' });
  };
}
