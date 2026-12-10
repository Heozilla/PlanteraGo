"""In-memory stand-ins for external services, used by tests instead of real network calls."""

from app.modules.auth.google import GoogleIdentity, InvalidGoogleToken


class FakeGoogleVerifier:
    """Maps raw id_token strings to identities; any unknown token is rejected."""

    def __init__(self) -> None:
        self.identities: dict[str, GoogleIdentity] = {}

    def add(
        self,
        token: str,
        *,
        sub: str,
        email: str,
        email_verified: bool = True,
        name: str | None = "An Nguyễn",
        picture: str | None = None,
    ) -> str:
        self.identities[token] = GoogleIdentity(
            sub=sub, email=email, email_verified=email_verified, name=name, picture=picture
        )
        return token

    async def verify(self, id_token: str) -> GoogleIdentity:
        try:
            return self.identities[id_token]
        except KeyError:
            raise InvalidGoogleToken("unknown test token") from None
