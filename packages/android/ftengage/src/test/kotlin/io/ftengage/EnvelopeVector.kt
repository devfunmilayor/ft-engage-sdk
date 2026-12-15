package io.ftengage

internal val envelopeVectorJson = """
{
  "kid": "c8f193e678e762f9",
  "serverPublicKey": "BB4YUy/UdUwC8wQdnHXOszuD/9gax85P6ILMscmLxYlupGwxHE4v9A3ZajZT5uRURdMt/khuztdcepDGoYiBwKM=",
  "ephemeralPrivate": "CQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQk=",
  "ephemeralPublic": "BHE1+k/ZOgnc6Yu/aBtL/PUOfA1jVOYq+wv/KjQpYXhl7UwfAt25Aj7lalV+UV1qncZsEfIglg3llDNN9Yh3ZyQ=",
  "iv": "AwMDAwMDAwMDAwMD",
  "nonce": "vector-nonce-0001",
  "call": {
    "m": "GET",
    "p": "/v1/me?x=1",
    "h": {
      "authorization": "Bearer vector-token"
    },
    "t": 1800000000000,
    "n": "vector-nonce-0001"
  },
  "request": {
    "v": 1,
    "kid": "c8f193e678e762f9",
    "epk": "BHE1+k/ZOgnc6Yu/aBtL/PUOfA1jVOYq+wv/KjQpYXhl7UwfAt25Aj7lalV+UV1qncZsEfIglg3llDNN9Yh3ZyQ=",
    "iv": "AwMDAwMDAwMDAwMD",
    "ct": "57SoFh9CDT3qoK8roti+FCaMKcTrhTDiYvaRCg9VyANdzbVTwqyHHDS+FGIwbQdaPMtc+NKQbY/4aNYFTGPxqCLMlayBldnrAm7hcNkN87YFmTMSRM1eeqWa0U5wfE7Hb9t/9fMJvZyArYEU5Ue1Nrsw7OXm4cVRRUWiBnWlcuy60n74XZHIdRVr3kgeHex3PalhOKyPP3q0s2+CVwJv4r00cYF1UzoaFe2YdpGq9jwl1GRj1sE8DVXxt4gF4OpuyxJ1CTnwJ/gb9Jl4KPrAwxW/tzoQIQEs5fbiUxsiaNxV/FwmL6MOJPZ4qVbxNITRWaJ8CHkBBcD/7uo4/NHFvI2X25T9XwFaRpnTN0BgCA0="
  },
  "reply": {
    "v": 1,
    "iv": "BQUFBQUFBQUFBQUF",
    "ct": "QY1uKzG21VKC3dut57Ys2yci9A/JJlAXMacTPKnwZwCVmNDIgnSxHQFPc5BIxpkFrwyS5cYQXvLeiYhJtXK7RPTxhwa2GEHbL8tgC1lrjVI41U8JBZRfgKm6hEMkJpLB9uxhW6ANHkQPxBFwhc+v4b3bPzCAT8p1xsXCT287ecFW6ehNu8Ee5idSh6VuD1PkHmsAMAfBKqGCxwMMPvQ5eRoq2BP70lOqnBbKhikSTlQek0jvQg+LToeUySPKTNACw48G6GvIrqbH8x5ABmGCVv84O9CWrz3wrEW4XhcYwJTV62/NDMYOTun0sbmTF7iQp5vex7nkdl4jP1l7Bo2kyJMcKu/HEG6W8UVnnRKucNA="
  },
  "answer": {
    "s": 200,
    "b": {
      "ok": true,
      "name": "Ada"
    }
  },
  "stream": {
    "hello": {
      "t": "hello",
      "v": 1,
      "kid": "c8f193e678e762f9",
      "epk": "BHE1+k/ZOgnc6Yu/aBtL/PUOfA1jVOYq+wv/KjQpYXhl7UwfAt25Aj7lalV+UV1qncZsEfIglg3llDNN9Yh3ZyQ="
    },
    "up": [
      {
        "plain": "{\"type\":\"connection_init\",\"payload\":{\"authorization\":\"Bearer vector-token\"}}",
        "frame": "yYLo4Jy7cV9mdBeqfZ8FFGhlQBL8NOti505RX3M3CGp0aNndJKqn0lU5zyK2k18QnAinxHSxWTlYJcqrwbqyp9vop0GsXaRPd5kyfHOoZJU3Ki1eFX++sv89Pg4iQQPg+pmK0FLSdswaSRglrJgbS43klJhu8ichiaq5zs6g4sPLvABrqpOyVg9jY0ROYYo1W162Y/UqHj7uiAj/3qVHrak54jEfXKRKKQmkDDLFGJg8CX2I/YT8W0RhMWW07gx76Osys7x/USIHrABWgr6Zz6usuf9EIdk+mXIEunyN9D3gR7gLHLn0705IltfRzHkOfW80vE7C5cOo9c+hAH2WadzSrpb6cY01qkE0OeY6vNw="
      },
      {
        "plain": "{\"id\":\"1\",\"type\":\"subscribe\",\"payload\":{\"query\":\"subscription { liveEvents { liveUsers } }\"}}",
        "frame": "Yxzb33McbWB7g1F0BJL+HDMsqy5+a0Sy5bhJSoflusWbMedsEXPqy/XaV3lWOl8bXB550tUiC0+KbRjQyaxHpWIOXmHVpB4OCwGHWzkI8z9MPD3vPJO0YE/EZYysceTJMfEgmKjZLAuezhmuMaOPmLeOBjyQj9VdeWdpAXGdrN+PpthxPkp568lAceI89tjNZvqRSOglGrQAERrGU9T0zLr7YTl7+EbSnjSOcSGMNxrEzuxpoODpcu9TYIybGVkvMO0OMJy8DdAAJOK6ssRiS4j08xh+0qVbAzmTLhcsSv4J3K1nPfr6ZSqxbrKpaqmznbDl6QQ5GK+9L7Wc+33uG5MDr0X9ybZ9Dg74RPiBPhM="
      }
    ],
    "down": [
      {
        "plain": "{\"type\":\"connection_ack\"}",
        "frame": "rbwfg3RSDqzIO0yNfZT8UPfw+B9EYiHkeIRJudg4UpNjb2fxNiWTFjRedYVYkDiKY189vL8P60n8M+jO6tV2AWkRqOSK8Zex2D0GV6uJkjl3PbG7yG9ujmDUmGWRzIm7DfTjsbXbaWYSGy4pKSsVWsNAXJxW54+8BVJ8NuVSF/gMf7qAot4hS54drlvPxAFwhEn1HZuNruva3Qc9QjNlYJt7AtYFuIPrfz5/2J7r6sVxfwxOxtPvKp2ka936dWPZ9+fpDBxAGTbwhj2I3EHsFeMWCE1+/ialbgLwppqZMIIgFEOhrdYXZekmmQ88l/Ca3hRhk+R7JBX7psL7KB2/9+wIqAhm9fhq5pPioVD61Oc="
      },
      {
        "plain": "{\"id\":\"1\",\"type\":\"next\",\"payload\":{\"data\":{\"liveEvents\":{\"liveUsers\":3}}}}",
        "frame": "Ap2KARLM53dO41gSUOlklzb2ciz4I6yMGNXTCGmAseJ45ga5w2FjM/RFPl9GbhWRJ5nW5xG5elNbBRsQZ4BBgCOZ27iM+2CnTUzpYMVJz+mOpTkqKSIrOxQA52D+3pOqthO8A+CAcq+bLL1tsBFLC3wv4R1g8lEfiRwF9D9ScA+29DUNdAIx83Ch60Bbrq6QNu0Y0d9uAGp4MC7C3GJB8lQsiC6EsvSvzypxG81Rb2WSiGx+jkkhp/NUi8F6m0ZH4wck5XWW9hG8pqa6I+S6RzizSmodTYhhdihiPkhvTzyiADD/rkGo/gzHd1wUbQ3xaL6+jfIqMNVaxc1Rk20DVQapnooSodn/PYdRebI1N0M="
      }
    ]
  }
}
"""
