"""Client HTTP du SDK EasyAd : version synchrone et version asynchrone."""

from __future__ import annotations

import hashlib
import json
import logging
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass
from typing import Any, Awaitable, Callable, Dict, List, Optional, Tuple

DEFAULT_BASE = "https://api.easyyad.com/api/v1/sdk/bot"
LOGGER = logging.getLogger("easyyad")


class EasyAdError(Exception):
    """Erreur renvoyée par EasyAd, ou impossibilité de le joindre."""

    def __init__(self, message: str, *, status: int = 0, code: str = "unknown",
                 retry_after_seconds: Optional[int] = None) -> None:
        super().__init__(message)
        self.status = status
        self.code = code
        self.retry_after_seconds = retry_after_seconds


@dataclass(frozen=True)
class Ad:
    """Une annonce prête à envoyer."""

    placement_id: str
    text: str
    reply_markup: Dict[str, Any]
    parse_mode: str = "HTML"
    image_url: Optional[str] = None
    label: str = "#Ad #EasyAd"
    confirm_within_seconds: int = 1800

    @classmethod
    def from_payload(cls, payload: Dict[str, Any]) -> "Ad":
        return cls(
            placement_id=payload["placement_id"],
            text=payload["text"],
            reply_markup=payload.get("reply_markup") or {},
            parse_mode=payload.get("parse_mode") or "HTML",
            image_url=payload.get("image_url"),
            label=payload.get("label") or "#Ad #EasyAd",
            confirm_within_seconds=int(payload.get("confirm_within_seconds") or 1800),
        )

    def to_telegram(self, chat_id: Any = None) -> Tuple[str, Dict[str, Any]]:
        """
        Message Telegram prêt à envoyer : ``(méthode, paramètres)`` de l'API Bot, pour toute bibliothèque.

        ``sendPhoto`` avec l'image (légende ≤ 1 024 caractères), ``sendMessage`` sinon. Exemples :
          aiogram 3 : ``await bot.session.make_request``… ou plus simplement, selon la méthode,
                      ``await bot.send_photo(**payload)`` / ``await bot.send_message(**payload)`` ;
          pyTelegramBotAPI : ``bot.send_photo(**payload)`` / ``bot.send_message(**payload)``.
        """
        base: Dict[str, Any] = {"parse_mode": self.parse_mode or "HTML"}
        if chat_id is not None:
            base["chat_id"] = chat_id
        if self.reply_markup:
            base["reply_markup"] = self.reply_markup
        if self.image_url and len(self.text) <= 1024:
            return "sendPhoto", {**base, "photo": self.image_url, "caption": self.text}
        return "sendMessage", {**base, "text": self.text}


@dataclass(frozen=True)
class Stats:
    """Chiffres du bot sur une période (voir ``EasyAd.stats``)."""

    period_days: int
    share_percent: float
    served: int
    shown: int
    unconfirmed: int
    clicks: int
    valid_clicks: int
    earned_usd: str
    pending_settlement: int
    daily: List[Dict[str, Any]]

    @classmethod
    def from_payload(cls, b: Dict[str, Any]) -> "Stats":
        return cls(
            period_days=int(b.get("period_days") or 0),
            share_percent=float(b.get("share_percent") or 0),
            served=int(b.get("served") or 0),
            shown=int(b.get("shown") or 0),
            unconfirmed=int(b.get("unconfirmed") or 0),
            clicks=int(b.get("clicks") or 0),
            valid_clicks=int(b.get("valid_clicks") or 0),
            earned_usd=str(b.get("earned_usd") or "0"),
            pending_settlement=int(b.get("pending_settlement") or 0),
            daily=list(b.get("daily") or []),
        )


def hash_user_id(user_id: Any, salt: str) -> str:
    """Empreinte stable d'un identifiant : nous n'avons jamais besoin de l'identifiant réel."""
    digest = hashlib.sha256(f"{salt}:{user_id}".encode("utf-8")).hexdigest()
    return digest[:32]


class _Base:
    """Réglages et traitement des réponses, partagés par les deux clients."""

    def __init__(
        self,
        api_key: str,
        *,
        base_url: str = DEFAULT_BASE,
        timeout: float = 4.0,
        raise_on_error: bool = False,
        user_salt: Optional[str] = None,
    ) -> None:
        if not api_key:
            raise EasyAdError("Clé EasyAd manquante : passez api_key=…", code="missing_api_key")
        self.api_key = api_key
        self.base_url = base_url.rstrip("/")
        self.timeout = timeout
        self.raise_on_error = raise_on_error
        self.user_salt = user_salt or api_key

    @property
    def is_test(self) -> bool:
        """True avec une clé de test (ea_test_…) : annonces factices, rien n'est compté ni payé."""
        return self.api_key.startswith("ea_test_")

    @staticmethod
    def _stats_path(days: int) -> str:
        d = max(1, min(90, int(days or 30)))
        return f"/stats?days={d}"

    @staticmethod
    def _stats_from(body: Optional[Dict[str, Any]]) -> Optional[Stats]:
        return Stats.from_payload(body) if body else None

    # -- préparation ----------------------------------------------------

    def _headers(self, with_body: bool) -> Dict[str, str]:
        headers = {"Authorization": f"Bearer {self.api_key}", "Accept": "application/json"}
        if with_body:
            headers["Content-Type"] = "application/json"
        return headers

    def _next_payload(self, user_id: Any, locale: Optional[str]) -> Dict[str, Any]:
        if user_id is None or user_id == "":
            raise EasyAdError(
                "user_id est requis : il sert à limiter la fréquence par utilisateur.",
                code="missing_user_id",
            )
        payload: Dict[str, Any] = {"user_ref": hash_user_id(user_id, self.user_salt)}
        if locale:
            payload["locale"] = locale
        return payload

    # -- traitement des réponses ----------------------------------------

    def _handle(self, status: int, text: str) -> Optional[Dict[str, Any]]:
        body: Optional[Dict[str, Any]]
        try:
            body = json.loads(text) if text else None
        except ValueError:
            body = None

        if status >= 400:
            code = (body or {}).get("error") or f"http_{status}"
            message = (body or {}).get("message") or f"EasyAd a répondu {status}."
            error = EasyAdError(
                message, status=status, code=code,
                retry_after_seconds=(body or {}).get("retry_after_seconds"),
            )
            # Un quota atteint est une réponse normale, pas une panne.
            if code == "frequency_capped":
                LOGGER.debug("EasyAd : quota de fréquence atteint pour cet utilisateur.")
                return None
            if self.raise_on_error:
                raise error
            LOGGER.warning("EasyAd : %s (%s)", message, code)
            return None

        return body

    def _failure(self, exc: BaseException) -> None:
        timeout = isinstance(exc, (TimeoutError, urllib.error.URLError)) and "timed out" in str(exc).lower()
        error = EasyAdError(
            f"EasyAd n'a pas répondu en {self.timeout} s." if timeout else f"EasyAd est injoignable : {exc}",
            code="timeout" if timeout else "network_error",
        )
        if self.raise_on_error:
            raise error
        LOGGER.warning("%s", error)
        return None

    @staticmethod
    def _ad_from(body: Optional[Dict[str, Any]]) -> Optional[Ad]:
        if not body or not body.get("ad"):
            return None
        return Ad.from_payload(body["ad"])


class EasyAd(_Base):
    """Client synchrone, sans dépendance : il n'utilise que la bibliothèque standard."""

    def next_ad(self, *, user_id: Any, locale: Optional[str] = None) -> Optional[Ad]:
        """Une annonce à montrer, ou ``None`` : rien à montrer, quota atteint, ou souci réseau."""
        return self._ad_from(self._request("POST", "/ads/next", self._next_payload(user_id, locale)))

    def mark_shown(self, placement_id: str) -> bool:
        """À appeler **après** l'envoi : c'est cette confirmation qui déclenche votre rémunération."""
        if not placement_id:
            return False
        quoted = urllib.parse.quote(placement_id, safe="")
        body = self._request("POST", f"/ads/{quoted}/shown", {})
        return bool(body and body.get("status") == "published")

    def health(self) -> Optional[Dict[str, Any]]:
        """Vérifie la clé et renvoie les réglages du bot. Pratique au démarrage."""
        return self._request("GET", "/health", None)

    def stats(self, days: int = 30) -> Optional[Stats]:
        """Chiffres du bot sur 1 à 90 jours : servies, confirmées, clics, gains réglés, détail par jour."""
        return self._stats_from(self._request("GET", self._stats_path(days), None))

    def serve(self, *, user_id: Any, send: Callable[[Ad], Any], locale: Optional[str] = None) -> bool:
        """
        Raccourci : demande, envoie via ``send``, confirme.

        Si ``send`` lève une exception, rien n'est confirmé — donc rien n'est facturé ni payé.
        """
        if not callable(send):
            raise EasyAdError("serve() a besoin de send= : la fonction qui envoie l'annonce.", code="missing_send")
        ad = self.next_ad(user_id=user_id, locale=locale)
        if ad is None:
            return False
        send(ad)
        return self.mark_shown(ad.placement_id)

    def _request(self, method: str, path: str, payload: Optional[Dict[str, Any]]) -> Optional[Dict[str, Any]]:
        data = json.dumps(payload).encode("utf-8") if payload is not None else None
        request = urllib.request.Request(
            self.base_url + path, data=data, method=method, headers=self._headers(payload is not None)
        )
        try:
            with urllib.request.urlopen(request, timeout=self.timeout) as response:
                return self._handle(response.status, response.read().decode("utf-8"))
        except urllib.error.HTTPError as exc:            # réponse reçue, mais code d'erreur
            return self._handle(exc.code, exc.read().decode("utf-8", errors="replace"))
        except EasyAdError:
            raise
        except Exception as exc:                          # réseau, DNS, TLS, délai dépassé
            return self._failure(exc)


class AsyncEasyAd(_Base):
    """
    Client asynchrone pour aiogram, python-telegram-bot et autres bots async.

    Nécessite ``httpx`` ou ``aiohttp``. Si aucune des deux n'est installée, l'erreur le dit
    clairement au démarrage plutôt qu'au premier appel en production.
    """

    def __init__(self, *args: Any, **kwargs: Any) -> None:
        super().__init__(*args, **kwargs)
        self._client_factory = self._detect_backend()
        self._client: Any = None              # connexion gardée d'un appel à l'autre (plus rapide)

    async def __aenter__(self) -> "AsyncEasyAd":
        return self

    async def __aexit__(self, *exc: Any) -> None:
        await self.aclose()

    async def aclose(self) -> None:
        """Ferme la connexion gardée ouverte. À appeler à l'arrêt du bot (ou utiliser ``async with``)."""
        client, self._client = self._client, None
        if client is not None:
            await (client.aclose() if self._client_factory == "httpx" else client.close())

    def _session(self) -> Any:
        if self._client is None:
            if self._client_factory == "httpx":
                import httpx

                self._client = httpx.AsyncClient(timeout=self.timeout)
            else:
                import aiohttp

                self._client = aiohttp.ClientSession(timeout=aiohttp.ClientTimeout(total=self.timeout))
        return self._client

    async def next_ad(self, *, user_id: Any, locale: Optional[str] = None) -> Optional[Ad]:
        return self._ad_from(await self._request("POST", "/ads/next", self._next_payload(user_id, locale)))

    async def mark_shown(self, placement_id: str) -> bool:
        if not placement_id:
            return False
        quoted = urllib.parse.quote(placement_id, safe="")
        body = await self._request("POST", f"/ads/{quoted}/shown", {})
        return bool(body and body.get("status") == "published")

    async def health(self) -> Optional[Dict[str, Any]]:
        return await self._request("GET", "/health", None)

    async def stats(self, days: int = 30) -> Optional[Stats]:
        return self._stats_from(await self._request("GET", self._stats_path(days), None))

    async def serve(
        self, *, user_id: Any, send: Callable[[Ad], Awaitable[Any]], locale: Optional[str] = None
    ) -> bool:
        if not callable(send):
            raise EasyAdError("serve() a besoin de send= : la fonction qui envoie l'annonce.", code="missing_send")
        ad = await self.next_ad(user_id=user_id, locale=locale)
        if ad is None:
            return False
        await send(ad)
        return await self.mark_shown(ad.placement_id)

    def _detect_backend(self) -> str:
        try:
            import httpx  # noqa: F401
            return "httpx"
        except ImportError:
            pass
        try:
            import aiohttp  # noqa: F401
            return "aiohttp"
        except ImportError as exc:
            raise EasyAdError(
                "AsyncEasyAd a besoin de httpx ou aiohttp : pip install httpx",
                code="missing_dependency",
            ) from exc

    async def _request(self, method: str, path: str, payload: Optional[Dict[str, Any]]) -> Optional[Dict[str, Any]]:
        url = self.base_url + path
        headers = self._headers(payload is not None)

        try:
            client = self._session()
            if self._client_factory == "httpx":
                response = await client.request(method, url, json=payload, headers=headers)
                return self._handle(response.status_code, response.text)

            async with client.request(method, url, json=payload, headers=headers) as response:
                return self._handle(response.status, await response.text())
        except EasyAdError:
            raise
        except Exception as exc:
            return self._failure(exc)
