Bitcoin Satellite is an application based on Bitcoin FIBRE and Bitcoin Core. It is the application used for transmission and reception of blocks over the Blockstream Satellite network. The transmitter nodes maintained by Blockstream use this application to send blocks over the satellite links. The receiver nodes maintained by users worldwide, in turn, rely on this application to receive blocks acquired via specialized satellite receiver hardware.

As a fork of Bitcoin Core, Bitcoin Satellite uses the same applications: `bitcoind` or `bitcoin-qt`. The difference is that it introduces two new options: `-udpmulticasttx` and `-udpmulticast`. These options implement the transmission and reception of data over one-way multicast-addressed UDP streams. Such UDP multicast streams can carry blockchain data with special formatting and mechanisms suitable for satellite transmissions.

In this guide, we thoroughly explain the mechanisms introduced by options `-udpmulticasttx` and `-udpmulticast`. More generally, we explain how Bitcoin Satellite works and how you can use it effectively. 

## Fundamental Concepts

To start, we shall explain some of the fundamental concepts. If you understand them now, you will have an easier time understanding the main features of Bitcoin Satellite.

### Forward Error Correction (FEC)

The main goal of forward error correction (FEC) mechanisms is to transport data objects reliably. In other words, an FEC mechanism increases the chances of recovering a data object despite the occurrence of data loss. For example, when receiving data over a satellite link, there are significant chances of missing parts of the data. So here is where FEC comes in. An FEC encoder will add redundant information to a data object. On the receiving end, in turn, an FEC decoder will try to recover the original data based on the received information, even if there are lots of errors or missing pieces.

In general, an FEC mechanism works as follows:

![fec_mechanism](uploads/77dece3d7f76bc61d597c35ad0dc9fd3/fec_mechanism.png)

That is, the sender applies the FEC coding, and the receiving end applies the decoding step. 

### Erasure FEC Coding

A particular category of FEC schemes consists of the so-called **erasure codes**. What's different about them is that they focus on the case of data received with missing pieces, rather than data acquired with errors. For example, suppose the original data can be split into several chunks of equal size, as follows: 

![data_chunks](uploads/c4e4fddbb01fbf714a65c785f728c8b5/data_chunks.png)

Next, suppose that all chunks are sent over a satellite link, but the receiver only gets some of them:

![erasures](uploads/de246d5d159e86b2c7c854756beb92c1/erasures.png)

That is, in this example, the receiver missed chunks 3 and 4.

The primary goal of an **erasure code** FEC mechanism is to fill the missing pieces, which are called **erasures**.

The way the mechanism works is again by using redundancy. Instead of transmitting only the original chunks of the data object, the transmitter will also send extra (redundant) chunks. With that, the receiving end can miss some chunks, but as long as it receives enough of them, it can still recover the original data. So the FEC mechanism becomes as in the following illustration:

You can think that one way to accomplish the same thing would be to transmit the original data chunks repeatedly. For example, instead of sending them only once, to send each one of them twice. Then, the receiver would have higher chances of collecting all the pieces of the data. However, the main point of using an erasure FEC mechanism is that it is designed to recover the data more efficiently. An FEC mechanism can recover the data much more efficiently than a simple data repetition strategy.

The primary efficiency mechanism is the ability to recover **any** missing piece based on **any** incoming chunk. We illustrated above an example where chunks 3 and 4 out of five fragments were missing on reception. However, suppose that the receiver, now featuring an FEC mechanism, does lose the same chunks (3 and 4), but receives two extra (redundant) chunks, like so:

![erasures_plus_redundancy](uploads/e9a25b7263ecd6a3da0b340ab93e1497/erasures_plus_redundancy.png)

In this case, a well designed FEC mechanism can recover the missing chunks (3 and 4) based on any other two extra chunks. In this illustration, the redundant fragments (6 and 7) would be enough for the receiver to fill the missing pieces. In contrast, a mechanism based on repetition needs to receive the exact duplicates of the missing pieces, that is, the copies of chunks 3 and 4, which is a far more inefficient approach. 

The erasure code FEC approach is the one of choice on Bitcoin Satellite.
With the specific transmission protocol used by the Blockstream Satellite network (the DVB-S2 standard), it turns out that the receivers only output correctly-recovered chunks of data. If a specific fragment of data is wrongly received, an integrity check will identify the problem and drop it. As a result, the receivers may only miss some chunks (the ones that are dropped), but never receive chunks with errors. Hence, the erasure coding FEC schemes are perfect for the job.

### UDP and Multicast Addressing

UDP is a connectionless protocol for transmitting data over a network. Once a UDP sender sends a message, it does not wait for a reply or acknowledgment from the recipient. Also, the UDP sender does not retransmit the data if the UDP recipient misses it (it cannot tell the recipient missed the message). Hence, this is a lightweight protocol suitable for one-way transmissions. It is opposed to the widely used TCP, which includes connections, retransmissions, and other features, but requires two-way communication. UDP is used in Bitcoin satellite primarily due to its one-way nature, as satellite receiver nodes can only receive data but not transmit.

The concept of multicast addressing refers to the destination of the UDP messages. A point-to-point UDP transmission scheme is called unicast-addressed. It consists of one sender node that posts a message to a specific recipient. In contrast, with multicast addressing, the UDP communication becomes point-to-multipoint. A sender node (think the satellite transmitters) will post a message for many recipients simultaneously (think the satellite receivers). A multicast receiver is any node that claims to be interested in a particular multicast destination address. This is the scheme used by options `-udpmulticast` and `-udpmulticasttx` introduced in Bitcoin Satellite.

## Blockstream Satellite Transmissions

Next, we shall discuss the data that the Blockstream Satellite network broadcasts worldwide using the Bitcoin Satellite application.

The Blockstream Satellite network continuously broadcasts three independent streams:

1. Newly mined blocks in real-time as they arise on the peer-to-peer (p2p) Bitcoin network.
2. The past 24h of blocks (past 144 blocks on average).
3. The full blockchain.

Stream 1 allows bitcoin satellite receiver (Rx) nodes to stay in sync with the blockchain promptly. As soon as a new block is mined, this block gets propagated over the satellite network. The satellite transmitter (Tx) nodes maintained by Blockstream use the full capacity of the satellite links (currently of ~1.6 Mbps) to transmit new blocks once they arise. Once a new block is fully propagated, and while waiting for the next block, the transmitters distribute the satellite link capacity among the streams 2 and 3. Conceptually, this multiplexing of stream looks as follows:

![sat_streams_multiplexing](uploads/af046cd4ab2337da7f5d0d972d853212/sat_streams_multiplexing.png)

Stream 2 (the past 24h of blocks) allows Rx nodes worldwide to recover from losses or temporary reception outages. A satellite receiver can experience complete interruptions or significant reception failures due to weather conditions (primarily under heavy rain). Stream 2 is what allows such receivers to recover from such circumstances. The satellite network allocates 96 kbps for this stream, so it runs at a relatively low bit rate, but enough to achieve its purpose.

Stream 3 continuously propagates the entire blockchain. One could set up a fresh new Bitcoin node with a satellite receiver and still achieve the full sync by receiving only from the Blockstream Satellite network. The network allocates approximately 1.5 Mbps to this stream. As a result, the complete sync can be accomplished in slightly more than 20 days.

## How Bitcoin Satellite Works

Bitcoin Satellite aims at transporting Bitcoin blocks reliably over the lossy satellite channels. That is, it tries to maximize the chances of carrying blocks successfully to receivers worldwide, despite the potential losses that each receiver can experience due to local weather conditions.

### Chunk Transmissions

The way it achieves reliable transport is largely based on the FEC schemes mentioned earlier, particularly the erasure coding. Each block is split into multiple chunks of data, each containing 1152 bytes. Given that the chunk size is fixed, it is the number of chunks that varies among blocks. While tiny blocks can be split into a few fragments, large ones can use more than a thousand chunks.

After splitting the original block, the Bitcoin Satellite sender node will post-process all chunks through the FEC encoder. The encoder takes the `x` original chunks and produces `y` completely different (FEC-encoded) chunks, where `y > x`. In order words, it encodes the data and adds redundancy. For example, when processing a block that originally divides into 1000 fragments, the sender will send 1110 FEC-encoded chunks, i.e., it will add 110 pieces of redundancy.

Each FEC chunk is sent on an independent UDP datagram with multicast addressing. The UDP multicast listeners (satellite receivers), in turn, collect the chunks and track whether a sufficient number of them have been received for each block. 

Each UDP datagram contains metadata in addition to the FEC chunk. The noteworthy metadata fields of each UDP message are the following:
- Hash prefix
- Original data object length
- Chunk ID

The hash prefix is a 64-bit prefix of the block hash. At first, the receivers rely on this information to organize which chunk belongs to each block. The *original data object length* is the information that allows receivers to figure out how many chunks are necessary for each block. Lastly, the chunk id is an identification (a sequence number) of the chunk. 

A receiver uses the metadata fields to process an incoming UDP message as follows. First, it will check the hash prefix and verify if it still needs chunks for this block. In the positive case, it will proceed. Next, it will check if it already has the incoming chunk (with the specific chunk ID). If not, it will proceed and store the chunk. Once it has a sufficient number of chunks (based on the original object length), it will finally feed the chunks into the FEC decoder and recover the data object.



