"""Writes the compact files the app reads offline (lib/core/offline/bytes.dart)."""

import gzip


class Writer:
    """Bytes with variable-length numbers: small values take one byte."""

    def __init__(self) -> None:
        self.data = bytearray()

    def number(self, value: int) -> None:
        if value < 0:
            raise ValueError(f"negative: {value}")
        while value > 0x7F:
            self.data.append(value & 0x7F | 0x80)
            value >>= 7
        self.data.append(value)

    def signed(self, value: int) -> None:
        self.number(value * 2 if value >= 0 else -value * 2 - 1)

    def text(self, value: str) -> None:
        raw = value.encode()
        self.number(len(raw))
        self.data += raw

    def position(self, at: tuple[int, int], last: tuple[int, int]) -> None:
        self.signed(at[0] - last[0])
        self.signed(at[1] - last[1])

    def gzipped(self) -> bytes:
        # No time stamp, so the same data gives the same file.
        return gzip.compress(bytes(self.data), 9, mtime=0)


def grid(lat: str | float, lon: str | float) -> tuple[int, int]:
    """A position in steps of 1e-5 degrees, about a metre."""
    return round(float(lat) * 1e5), round(float(lon) * 1e5)


class Pool(dict):
    """Numbers things in the order they come."""

    def of(self, key: object) -> int:
        return self.setdefault(key, len(self))


class Reader:
    """Reads what a Writer wrote."""

    def __init__(self, data: bytes) -> None:
        self.data = data
        self.at = 0

    def number(self) -> int:
        value = shift = 0
        while True:
            byte = self.data[self.at]
            self.at += 1
            value |= (byte & 0x7F) << shift
            if byte < 0x80:
                return value
            shift += 7

    def text(self) -> str:
        size = self.number()
        self.at += size
        return self.data[self.at - size : self.at].decode()
