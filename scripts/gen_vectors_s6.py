import os
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

KEY = bytes.fromhex("2b7e151628aed2a6abf7158809cf4f3c")
IV  = bytes.fromhex("000102030405060708090a0b0c0d0e0f")
CTR = bytes.fromhex("f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff")

def generate_plaintext(num_blocks: int) -> bytes:
    data = bytearray()
    for b in range(num_blocks):
        for w in range(4):
            val = (((b & 0xFFFF) << 16) | (w & 0xFFFF)) ^ 0xA5A55A5A
            data.extend(val.to_bytes(4, byteorder="big"))
    return bytes(data)

def run_aes(mode_name: str, decrypt: bool, data: bytes) -> bytes:
    if mode_name == "ECB":
        m = modes.ECB()
    elif mode_name == "CBC":
        m = modes.CBC(IV)
    elif mode_name == "CTR":
        m = modes.CTR(CTR)
    else:
        raise ValueError("Modo inválido")

    cipher = Cipher(algorithms.AES(KEY), m)
    ctx = cipher.decryptor() if decrypt else cipher.encryptor()
    return ctx.update(data) + ctx.finalize()

def write_words(f, data: bytes):
    for i in range(0, len(data), 4):
        word = int.from_bytes(data[i:i+4], byteorder="big")
        f.write(f"{word:08x}\n")

def main():
    os.makedirs("tb/vectors", exist_ok=True)
    block_counts = [1, 2, 256]
    modes_list = [("ECB", 0), ("CBC", 1), ("CTR", 5)]

    with open("tb/vectors/vectors_s6.hex", "w") as f:
        for mode_name, mode_code in modes_list:
            for nb in block_counts:
                pt = generate_plaintext(nb)
                ct = run_aes(mode_name, decrypt=False, data=pt)
                pt_rec = run_aes(mode_name, decrypt=True, data=ct)
                assert pt == pt_rec, f"Falha de consistência em {mode_name} {nb}"

                f.write(f"// {mode_name} ENCRYPT {nb} BLOCKS\n")
                f.write(f"{mode_code:08x}\n{0:08x}\n{nb:08x}\n")
                write_words(f, pt)
                write_words(f, ct)

                f.write(f"// {mode_name} DECRYPT {nb} BLOCKS\n")
                f.write(f"{mode_code:08x}\n{1:08x}\n{nb:08x}\n")
                write_words(f, ct)
                write_words(f, pt)

    print("Vetores gerados com sucesso em tb/vectors/vectors_s6.hex")

if __name__ == "__main__":
    main()
