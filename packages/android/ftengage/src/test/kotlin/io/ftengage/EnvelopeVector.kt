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
  }
}
"""
