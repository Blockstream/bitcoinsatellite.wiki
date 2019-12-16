FIBRE/Bitcoin Serialization

The sequence is as follows:

1. The structure/class that we want to make se(de)rialisation-capable calls the `ADD_SERIALIZE_METHODS` macro:


```c++
struct PrefilledTransaction {
    // Used as an offset since last prefilled tx in CBlockHeaderAndShortTxIDs,
    // as a proper transaction-in-block-index in PartiallyDownloadedBlock
    uint16_t index;
    CTransactionRef tx;

    ADD_SERIALIZE_METHODS;

    template <typename Stream, typename Operation>
    inline void SerializationOp(Stream& s, Operation ser_action) {
        uint64_t idx = index;
        READWRITE(COMPACTSIZE(idx));
        if (idx > std::numeric_limits<uint16_t>::max())
            throw std::ios_base::failure("index overflowed 16-bits");
        index = idx;
        if (s.GetType () & SER_FEC) {
            READWRITE(CTxCompressorCodec(tx));
        }
        else {
            READWRITE(tx);
        }
    }
};
```

2. The  `ADD_SERIALIZE_METHODS` macro, defined in `serialize.h`, includes `Serialize` and `Unserialize` as member functions of the class/struct that called it.

```c++
#define ADD_SERIALIZE_METHODS                                         \
    template<typename Stream>                                         \
    void Serialize(Stream& s) const {                                 \
        NCONST_PTR(this)->SerializationOp(s, CSerActionSerialize());  \
    }                                                                 \
    template<typename Stream>                                         \
    void Unserialize(Stream& s) {                                     \
        SerializationOp(s, CSerActionUnserialize());                  \
    }
```

3. In the structure/class that we want to make se(de)rialisation-capable, we then override the behaviour of `SerializationOp`. This will then lead to `Serialize` and `Unserialize` being customised to the specific struct/class. In the above example, note:

```c++
    template <typename Stream, typename Operation>
    inline void SerializationOp(Stream& s, Operation ser_action) {
        uint64_t idx = index;
        READWRITE(COMPACTSIZE(idx));
        if (idx > std::numeric_limits<uint16_t>::max())
            throw std::ios_base::failure("index overflowed 16-bits");
        index = idx;
        if (s.GetType () & SER_FEC) {
            READWRITE(CTxCompressorCodec(tx));
        }
        else {
            READWRITE(tx);
        }
    }
```

Note that in `ADD_SERIALIZE_METHODS`, `Serialize` calls `SerializationOp` with argument `CSerActionSerialize()`, whereas `Unserialize` calls it with argument `CSerActionUnserialize()`. These two are defined in `serialize.h` as follows:

```c++
/**
 * Support for ADD_SERIALIZE_METHODS and READWRITE macro
 */
struct CSerActionSerialize
{
    constexpr bool ForRead() const { return false; }
};
struct CSerActionUnserialize
{
    constexpr bool ForRead() const { return true; }
};
```

In compile time, then, this is used within the `READWRITE` macro, which is defined as:

```c++
#define READWRITE(obj)      (::SerReadWrite(s, (obj), ser_action))
```

Lastly, there are two definitions of `SerReadWrite`, given below:

```c++
template<typename Stream, typename T>
inline void SerReadWrite(Stream& s, const T& obj, CSerActionSerialize ser_action)
{
    ::Serialize(s, obj);
}

template<typename Stream, typename T>
inline void SerReadWrite(Stream& s, T&& obj, CSerActionUnserialize ser_action)
{
    ::Unserialize(s, std::forward<T>(obj));
}
```

In the end, because `READWRITE` gets `ser_action` in compile time, it will then be replaced with the correct `SerReadWrite` implementation, with either `::Serialize` or `::Unserialize`.

4. The `::Serialize` or `::Unserialize` call gets its behavior by the templated associated to the object's type.  There are many definitions, for example basic ones like below:

```c++
template<typename Stream> inline void Serialize(Stream& s, char a    ) { ser_writedata8(s, a); } // TODO Get rid of bare char
template<typename Stream> inline void Serialize(Stream& s, int8_t a  ) { ser_writedata8(s, a); }
template<typename Stream> inline void Serialize(Stream& s, uint8_t a ) { ser_writedata8(s, a); }
template<typename Stream> inline void Serialize(Stream& s, int16_t a ) { ser_writedata16(s, a); }
template<typename Stream> inline void Serialize(Stream& s, uint16_t a) { ser_writedata16(s, a); }
template<typename Stream> inline void Serialize(Stream& s, int32_t a ) { ser_writedata32(s, a); }
template<typename Stream> inline void Serialize(Stream& s, uint32_t a) { ser_writedata32(s, a); }
template<typename Stream> inline void Serialize(Stream& s, int64_t a ) { ser_writedata64(s, a); }
template<typename Stream> inline void Serialize(Stream& s, uint64_t a) { ser_writedata64(s, a); }
template<typename Stream> inline void Serialize(Stream& s, float a   ) { ser_writedata32(s, ser_float_to_uint32(a)); }
template<typename Stream> inline void Serialize(Stream& s, double a  ) { ser_writedata64(s, ser_double_to_uint64(a)); }
template<typename Stream> inline void Serialize(Stream& s, Span<const unsigned char> span) { s.write(CharCast(span.data()), span.size()); }
template<typename Stream> inline void Serialize(Stream& s, Span<unsigned char> span) { s.write(CharCast(span.data()), span.size()); }

template<typename Stream> inline void Unserialize(Stream& s, char& a    ) { a = ser_readdata8(s); } // TODO Get rid of bare char
template<typename Stream> inline void Unserialize(Stream& s, int8_t& a  ) { a = ser_readdata8(s); }
template<typename Stream> inline void Unserialize(Stream& s, uint8_t& a ) { a = ser_readdata8(s); }
template<typename Stream> inline void Unserialize(Stream& s, int16_t& a ) { a = ser_readdata16(s); }
template<typename Stream> inline void Unserialize(Stream& s, uint16_t& a) { a = ser_readdata16(s); }
template<typename Stream> inline void Unserialize(Stream& s, int32_t& a ) { a = ser_readdata32(s); }
template<typename Stream> inline void Unserialize(Stream& s, uint32_t& a) { a = ser_readdata32(s); }
template<typename Stream> inline void Unserialize(Stream& s, int64_t& a ) { a = ser_readdata64(s); }
template<typename Stream> inline void Unserialize(Stream& s, uint64_t& a) { a = ser_readdata64(s); }
template<typename Stream> inline void Unserialize(Stream& s, float& a   ) { a = ser_uint32_to_float(ser_readdata32(s)); }
template<typename Stream> inline void Unserialize(Stream& s, double& a  ) { a = ser_uint64_to_double(ser_readdata64(s)); }
template<typename Stream> inline void Unserialize(Stream& s, Span<unsigned char> span) { s.read(CharCast(span.data()), span.size()); }

template<typename Stream> inline void Serialize(Stream& s, bool a)    { char f=a; ser_writedata8(s, f); }
template<typename Stream> inline void Unserialize(Stream& s, bool& a) { char f=ser_readdata8(s); a=f; }
```

And there are also definitions for more complex types. Like for example a `shared_ptr`:

```c++
template<typename Stream, typename T> void Serialize(Stream& os, const std::shared_ptr<const T>& p);
template<typename Stream, typename T> void Unserialize(Stream& os, std::shared_ptr<const T>& p);

...

/**
 * shared_ptr
 */
template<typename Stream, typename T> void
Serialize(Stream& os, const std::shared_ptr<const T>& p)
{
    Serialize(os, *p);
}

template<typename Stream, typename T>
void Unserialize(Stream& is, std::shared_ptr<const T>& p)
{
    p = std::make_shared<const T>(deserialize, is);
}
```

Importantly, there are default `Serialize` and `Unserialize` implementations that will call the respective `Serialize` and `Unserialize` implementations of the object. 

```c++
/**
 * If none of the specialized versions above matched, default to calling member function.
 */
template<typename Stream, typename T>
inline void Serialize(Stream& os, const T& a)
{
    a.Serialize(os);
}

template<typename Stream, typename T>
inline void Unserialize(Stream& is, T&& a)
{
    a.Unserialize(is);
}
```

That default implementations above complete the cycle. For example, for `READWRITE(CTxCompressorCodec(tx))`, the serialisation sequence becomes:
- `READWRITE(CTxCompressorCodec(tx));`
- `SerReadWrite(s, CTxCompressorCodec(tx), CSerActionSerialize())`
- `Serialize(s, CTxCompressorCodec(tx));`
- Default serialize: CTxCompressorCodec(tx).Serialize(s)
- which calls the serialise of `CTxCompressorCodec`, defined below:

```c++
struct CTxCompressorCodec
{
    boost::variant<CMutableTransaction*, CTransaction const*, CTransactionRef*> tx;

public:
    explicit CTxCompressorCodec(CTransactionRef& txin) : tx(&txin) {}
    explicit CTxCompressorCodec(CTransaction const& txin) : tx(&txin) {}
    explicit CTxCompressorCodec(CMutableTransaction &txin) : tx(&txin) {}

    ADD_SERIALIZE_METHODS;

    template <typename Stream, typename Operation>
    void SerializationOp(Stream& s, Operation ser_action)
    {
        if (ser_action.ForRead()) {
            if (boost::get<CTransactionRef*>(&tx) != nullptr) {
                CMutableTransaction local_tx;
                decompressTransaction(s, local_tx);
                *boost::get<CTransactionRef*>(tx) = MakeTransactionRef(local_tx);
            }
            else {
                decompressTransaction(s, *boost::get<CMutableTransaction*>(tx));
            }
        }
        else {
            if (boost::get<CTransactionRef*>(&tx) != nullptr) {
               compressTransaction(s, **boost::get<CTransactionRef*>(tx));
            }
            else {
               compressTransaction(s, *boost::get<CTransaction const*>(tx));
            }
        }
    }
};
```

Lastly, in the specific case of the above `SerializationOp`, `compressTransaction` will finally lead to serialisations:

```c++
template <typename Stream>
void compressTransaction(Stream& s, CTransaction const& tx)
{
    uint8_t const TxHeader = GenerateTxHeader(tx.nLockTime, tx.nVersion);

    s << TxHeader;
```

5. A stream object calls `Serialize` or `Unserialize` through operators `<<` or `>>`.

For example, in `udprelay`, function `UDPFillMessagesFromBlock` serializes the block header to a `VectorOutputStream` like so:

```c++
    CBlockHeaderAndLengthShortTxIDs headerAndIDs(block, true);
    std::vector<unsigned char> header_data;
    header_data.reserve(2500 + 8 * block.vtx.size()); // Rather conservatively high estimate
    VectorOutputStream stream(&header_data, SER_NETWORK | SER_FEC, PROTOCOL_VERSION);
    stream << headerAndIDs;
```

The `VectorOutputStream`, in turn, which is defined in `streams.h`, overrides the `<<` operator like so

```c++
class VectorOutputStream {
...
public:
...
    template <typename T>
    VectorOutputStream& operator<<(const T& obj) {
        ::Serialize(*this, obj);
        return *this;
    }
...
};
```

In other words, `stream <<` will call `Serialize` from `headerAndIDs` (from the  `CBlockHeaderAndLengthShortTxIDs` object). This, in turn, will trigger some recurrent serialisations of each components. For example, it will ultimately lead to ` READWRITE(prefilledtxn)`.


