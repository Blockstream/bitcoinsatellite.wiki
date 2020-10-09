# Bitcoin Satellite

<!-- markdown-toc start - Don't edit this section. Run M-x markdown-toc-generate-toc again -->
**Table of Contents**

- [Bitcoin Satellite](#bitcoin-satellite)
    - [Fundamental Concepts](#fundamental-concepts)
        - [Forward Error Correction (FEC)](#forward-error-correction-fec)
        - [Erasure FEC Coding](#erasure-fec-coding)
        - [UDP and Multicast Addressing](#udp-and-multicast-addressing)
    - [Satellite Transmissions](#satellite-transmissions)
    - [Satellite Reception](#satellite-reception)
    - [How Bitcoin Satellite Achieves Reliable Transport of Blocks](#how-bitcoin-satellite-achieves-reliable-transport-of-blocks)
        - [FEC Chunk Generation and Decoding](#fec-chunk-generation-and-decoding)
        - [FEC Chunk Encapsulation and Tracking](#fec-chunk-encapsulation-and-tracking)
        - [Interleaved Chunk Transmissions](#interleaved-chunk-transmissions)
        - [FEC Overhead and Protection from Satellite Outages](#fec-overhead-and-protection-from-satellite-outages)
        - [Out-of-order Block Processing](#out-of-order-block-processing)
    - [Data Structures Used to Transport Blocks over Bitcoin Satellite](#data-structures-used-to-transport-blocks-over-bitcoin-satellite)
    - [How Bitcoin Satellite Improves Block Transmission Speeds](#how-bitcoin-satellite-improves-block-transmission-speeds)
    - [Compressed Transactions](#compressed-transactions)
    - [Monitoring a Bitcoin Satellite Rx Node](#monitoring-a-bitcoin-satellite-rx-node)
        - [Monitoring the FEC decoding process](#monitoring-the-fec-decoding-process)
        - [Monitoring the Txn Hit Ratio](#monitoring-the-txn-hit-ratio)
        - [Observing Out-of-Order Block Receptions](#observing-out-of-order-block-receptions)

<!-- markdown-toc end -->
<!-- pdf start -->
[PDF Version](doc/bitcoin-satellite.pdf)
<!-- pdf end -->

Bitcoin Satellite is an application based on [Bitcoin
FIBRE](https://bitcoinfibre.org) and [Bitcoin Core](https://bitcoincore.org). It
is the application used for transmission and reception of blocks over the
[Blockstream Satellite network](https://blockstream.com/satellite). The
transmitter (Tx) nodes maintained by Blockstream use this application to send
blocks over the satellite links. The receiver (Rx) nodes run by users worldwide,
in turn, rely on this application in conjunction with specialized receiver
hardware to receive the blocks from space.

As a fork of Bitcoin Core, Bitcoin Satellite uses the same applications:
`bitcoind` or `bitcoin-qt`. The difference is that it introduces two new
options: `-udpmulticasttx` and `-udpmulticast`. These options implement the
transmission and reception of data over one-way multicast-addressed UDP
streams. Such UDP multicast streams can carry blockchain data with special
mechanisms that are suitable for satellite transmissions.

You can install Bitcoin Satellite directly from Blockstream Satellite's 
command-line interface (blocksat-cli). Please refer to the [project's documentation](https://github.com/Blockstream/satellite/blob/master/doc/bitcoin.md) for further
instructions.

In this guide, we thoroughly explain the mechanisms introduced by options
`-udpmulticasttx` and `-udpmulticast`. More generally, we explain how Bitcoin
Satellite works and how you can use it effectively.

## Fundamental Concepts

To start, we shall explain some of the fundamental concepts. If you understand
them now, you will have an easier time understanding the main features of
Bitcoin Satellite.

### Forward Error Correction (FEC)

The main goal of a forward error correction (FEC) mechanism is to transport data
reliably over a communication channel that can corrupt the data (i.e., a lossy
channel). An FEC mechanism increases the chances of recovering a data object
despite the occurrence of data loss. For example, when receiving data over a
satellite link, the receiver will often miss parts of the data. In this context,
an FEC scheme comes handy.

An *FEC encoder* adds redundant information to a data object. On the receiving
end, in turn, an *FEC decoder* tries to recover the original data based on the
received information (including the added redundancy). If the excess (redundant)
information is sufficiently long, the receiver can recover the data even if
there are lots of errors or missing pieces.

In general, an FEC mechanism works as follows:

![General operation of FEC encoders and decoders.](img/fec_mechanism.png)

That is, the sender applies the FEC encoding, and the receiving end executes the
decoding step.

### Erasure FEC Coding

A particular type of FEC scheme consists of the so-called **erasure
codes**. What's different about them is that they focus on the case of data
received with missing pieces, rather than data acquired with errors. For
example, suppose the original data can be split into several chunks of equal
size, as follows:

![Example of data object split into equal-sized chunks.](img/data_chunks.png)

Next, suppose that all chunks are sent over a satellite link, but the receiver
only gets some of them:

![Erasures: missing chunks of data.](img/erasures.png)

That is, in this example, the receiver misses chunks 3 and 4.

The primary goal of an **erasure code** FEC mechanism is to fill the missing
pieces, which are called **erasures**.

The way the mechanism works is again by using redundancy. Instead of
transmitting only the original chunks of the data object, the transmitter also
sends extra (redundant) chunks. With that, the receiving end can tolerate the
loss of some chunks. As long as the receiver gets enough chunks, it can still
recover the original data. Thus, the FEC mechanism becomes as in the following
illustration:

![General operation of an erasure coding FEC mechanism.](img/erasure_fec_mechanism.png)

You can think that one way to accomplish the same thing would be to transmit the
original data chunks repeatedly. For example, instead of sending them only once,
to send each one of them twice. Then, the receiver would have higher chances of
collecting all the pieces of the data. However, an erasure FEC mechanism can
recover the data much more efficiently than a simple data repetition strategy.

The primary efficiency mechanism is the ability to recover the original data
based on **any** sufficient set of distinct chunks. We illustrated above an
example where chunks 3 and 4 out of five fragments were missing on
reception. However, suppose that the receiver, now featuring an FEC mechanism,
does lose chunks 3 and 4, but receives two extra (redundant) chunks, like so:

![Reception of redundant FEC chunks.](img/erasures_plus_redundancy.png)

In this example, a well designed FEC mechanism can recover the original data
based on the received set of five distinct chunks (chunks 1, 2, 5, 6, and 7),
even though chunks 6 and 7 (redundant fragments) are not exactly identical to
the missing chunks 3 and 4. If there are two missing chunks, the receiver can
complete the FEC decoding as soon as it acquires two extra (distinct) chunks. In
contrast, a mechanism based on repetition needs to receive the exact missing
pieces. In this case, it would wait until the repetitions of chunks 3 and 4
come, which is a far more inefficient approach.

The erasure coding approach is the one of choice on Bitcoin Satellite. With the
specific transmission protocol used by the Blockstream Satellite network (the
DVB-S2 standard), it turns out that the receivers only output
correctly-recovered chunks of data. If a specific fragment of data is wrongly
received, an *integrity check* identifies the problem and drops the chunk. As a
result, the receivers may only miss some chunks (the ones that are dropped), but
never receive chunks with errors. Hence, an erasure coding FEC scheme is
perfectly suitable to overcome the chunk losses.

### UDP and Multicast Addressing

UDP is a connectionless protocol for transmitting data over a network. Once a
UDP sender sends a message, it does not wait for a reply or an acknowledgment
from the recipient. Also, the UDP sender does not retransmit the data if the UDP
recipient misses it (it cannot tell whether the recipient missed the
message). Hence, UDP is a lightweight protocol suitable for one-way
transmissions. It is opposed to the widely used TCP, which includes connections,
retransmissions, and other features, but requires two-way communication. UDP is
used in Bitcoin satellite primarily due to its one-way nature, as satellite
receiver nodes can only receive data but not transmit.

The concept of multicast addressing refers to the destination of the UDP
messages. A point-to-point UDP transmission scheme is called
unicast-addressed. It consists of one sender node that posts a message to a
specific recipient. In contrast, with multicast addressing, the communication
becomes point-to-multipoint. A multicast transmitter node (think the satellite
transmitters) sends a message for many recipients simultaneously (the satellite
receivers). A multicast receiver, in turn, consists of any node or application
that claims to be interested in a particular multicast destination address. As
discussed later, the `bitcoind` application of Bitcoin Satellite will be such a
multicast listener claiming interest on a specific destination address.

## Satellite Transmissions

Next, we discuss the Blockstream Satellite transmissions that originate from the
Bitcoin Satellite application. We shall distinguish the transmissions in terms
of *streams* and *channels*. The term *stream* refers to a continuous sequence
of multicast-addressed UDP packets. In contrast, a *channel* represents a
one-way communication link between a Tx node and an Rx node.

The Blockstream Satellite network continuously broadcasts three independent
streams:

- **Stream 1**: Newly mined blocks in real-time as they arise on the
peer-to-peer (p2p) Bitcoin network.
- **Stream 2**: The past 24h of blocks (past 144 blocks on average).
- **Stream 3**: The full blockchain.

The three streams are sent through two channels:

- **Channel 1**: 96 kbps link carrying Streams 1 and 2.
- **Channel 2**: 1.5 Mbps link carrying Streams 1 and 3.

**Stream 1** allows bitcoin satellite receiver (Rx) nodes to stay in sync with
the blockchain in real-time. As soon as a new block is mined, this block gets
propagated over the satellite network. The satellite Tx nodes maintained by
Blockstream use the full capacity of the satellite links (i.e., both channels)
to transmit new blocks once they arise. Once a new block is fully propagated,
and while waiting for the next block, the transmitters distribute the satellite
link capacity (the channels) among the streams 2 and 3. Thus, conceptually, the
multiplexing of streams over time looks as follows:

![Time multiplexing of Blockstream Satellite streams.](img/sat_streams_multiplexing.png)

where it should be noted that Stream 1 only runs when there is a new block to
send and then sleeps until the next block.

**Stream 2** (the past 24h of blocks) allows Rx nodes to recover from losses or
temporary reception outages. A satellite receiver can experience complete
interruptions or significant reception failures due to weather conditions
(primarily under heavy rain). Stream 2 repeats the recently mined blocks and the
past 24h of blocks, such that even if the receiver misses a block on Stream 1,
it can still get its repetition on Stream 2.

The satellite network sends Stream 2 through Channel 1. Hence, it allocates up
to 96 kbps for Stream 2. Compared to the full satellite capacity (currently of
~1.6 Mbps), this stream runs at a relatively low bit rate. However, this rate is
enough to achieve the repetition of the past 24h of blocks in less than 24h.

**Stream 3** continuously propagates the entire blockchain. One could set up a
fresh new Bitcoin node attached to a satellite receiver and still achieve the
full sync (i.e., the [initial block
download](https://bitcoin.org/en/full-node#initial-block-downloadibd)) by
receiving only from the Blockstream Satellite network while disconnected from
the internet.

The network sends Stream 3 over Channel 2. Hence, it allocates up to
approximately 1.5 Mbps to Stream 3. As a result, the complete sync can be
accomplished in slightly more than 20 days.

The Blockstream Satellite transmitter nodes (maintained by Blockstream) generate
the three referred streams using only two instances of option `-udpmulticasttx`
on their `bitcoin.conf` files. This is because a `-udpmulticasttx` instance
always transmits newly mined blocks. Hence, there is no need to set up a
dedicated `-udpmulticasttx` instance just for Stream 1. The first
`-udpmulticasttx` instance of the transmitter nodes runs Stream 2 and
contributes to Stream 1. Similarly, the second `-udpmulticasttx` instance runs
Stream 3 and part of Stream 1. Effectively, each `-udpmulticasttx` instance
feeds an independent channel.

The two Blockstream Satellite channels have noteworthy differences. Channel 1
(carrying Stream 2 and part of Stream 1) has low throughput and is carried on a
modulation scheme that can be received even under poor weather conditions (refer
to the [satellite receiver
documentation](https://github.com/Blockstream/satellite/blob/master/doc/antenna-pointing.md#optimize-the-snr)). In
contrast, Channel 2 (carrying Stream 3 and part of Stream 1) has substantially
higher throughput, but goes on a modulation scheme that requires considerably
better signal quality on the receiving end. In the end, as mentioned in the
[receiver
documentation](https://github.com/Blockstream/satellite/blob/master/doc/hardware.md#satellite-dish),
Channel 2 may not be received at all times, and it generally requires better
receiver hardware.

## Satellite Reception

A [Blockstream Satellite
receiver](https://github.com/Blockstream/satellite#hardware) receives the
multicast-addressed UDP packets sent over satellite. Upon reception, these
messages are conveyed over the local network to the interested multicast
listeners. The Bitcoin Satellite application is one of such listeners.

A Bitcoin Satellite Rx node runs `bitcoind` with option `-udpmulticast` on its
`bitcoin.conf` file. This option leads to `bitcoind` joining the multicast
listeners interested in the particular address (`239.0.0.2:4434`) to which the
Blockstream Satellite transmitters send the UDP packets.

## How Bitcoin Satellite Achieves Reliable Transport of Blocks

Bitcoin Satellite aims at transporting Bitcoin blocks reliably over the lossy
satellite channels. That is, it tries to maximize the chances of carrying blocks
successfully to receivers worldwide, despite the random losses that each
receiver can experience, mostly due to local weather conditions.

The way it achieves reliable transport is based on the [FEC
schemes](#forward-error-correction-fec) mentioned earlier, particularly the
[erasure coding approach](#erasure-fec-coding). Each block is split into
multiple chunks of data, which we call *FEC chunks*. Then, the FEC chunks
corresponding to hundreds of blocks are alternated over time to maximize the
outage interval that a receiver can tolerate. This process is thoroughly
explained next.

### FEC Chunk Generation and Decoding

As mentioned earlier, each block transmitted via the UDP multicast service
(option `-udpmulticasttx`) is first split into multiple chunks of data, each
containing 1152 bytes. Subsequently, the Bitcoin Satellite sender node
post-processes all chunks of a block through the so-called *FEC encoder*. The
encoder takes `x` original fragments and produces `y` completely different
(FEC-encoded) chunks, where `y > x`. In other words, it encodes (modifies) the
data to facilitate decoding and adds extra (redundant) chunks (given that `y >
x`). For example, when processing a block that originally occupies 1000
fragments, the transmitter node sends 1110 FEC chunks, i.e., it adds 110 pieces
of redundancy.

Each FEC chunk is sent on an independent [multicast-addressed UDP
datagram](#udp-and-multicast-addressing). The UDP multicast listeners (satellite
receivers), in turn, collect the chunks and track whether a sufficient number of
them has been received for each block. Once a sufficient number of FEC chunks
has been acquired, the receiver decodes the block from the FEC-encoded
object. Finally, it processes the FEC-decoded block through the usual Bitcoin
Core processing mechanisms.

In most cases, the Rx node can decode a block by receiving any combination of
`x` distinct chunks, where, once again, `x` represents the number of fragments
derived from the original block (before the FEC encoding). Hence, the receiver
needs to track how many different chunks it has acquired for each block coming
via satellite. Once it has `x` unique chunks for a given block, it starts trying
to decode the FEC object.

The actual number of chunks sent by the transmitter nodes for each block is `y`,
where `y > x` such that there are `y - x` excess chunks. This excess number
corresponds to the number of chunks that the Rx node can miss while still being
able to recover the block. In the example where the Tx node sends `y=1110`
chunks for a block that originally has `x=1000`, an Rx node can miss up to `110`
chunks and still recover the block.

So the two key elements of the decoding process are: 1) redundancy; and 2)
efficient data recovery mechanism provided by the FEC scheme. The redundancy
element comes from the transmitter sending `y` FEC chunks for each block of `x`
original chunks, with `y > x`. The efficient data recovery comes from the FEC
scheme's ability to recover the original data from any set of `x` distinct
chunks on the receiving end. It implies that the Rx node can lose any set of
`y - x` chunks safely most of the time.

### FEC Chunk Encapsulation and Tracking

The next question is how the Rx node can track the incoming FEC chunks.  The
Bitcoin Satellite implementation uses the encapsulation protocol from [Bitcoin
FIBRE](https://bitcoinfibre.org) with minor modifications. This protocol adds
enough information into the UDP packets to allow receivers to track the incoming
FEC chunks.

In essence, each UDP datagram contains metadata in addition to the actual FEC
chunk. The noteworthy metadata fields are the following:

- Hash prefix
- Original data object length
- Chunk ID

The *hash prefix* is a 64-bit prefix of the block hash. At first, the receivers
rely on this information to organize which chunk belongs to each block. The
*original data object length* is the information that allows receivers to figure
out how many chunks are necessary for each block.  That is, it gives enough
information to compute `x`, the number of fragments derived from the original
block (before FEC encoding). Lastly, the *chunk ID* is the identification number
of the chunk, which can be used to track the unique (distinct) FEC chunks
received for each FEC-encoded block.

A receiver uses the metadata fields to process an incoming UDP message as
follows. When the first message of a block is received, the node computes the
minimum required number of unique chunks based on the *original data object
length* metadata field. For each subsequent FEC chunk received, it verifies
whether it still needs chunks for the block with the given *hash prefix*. In the
positive case, it proceeds. Next, it checks whether it already has the incoming
chunk (with the specific *chunk ID*). If not, it stores the chunk. Finally, once
it has a sufficient number of chunks, it feeds the chunks into the FEC decoder
and recovers the data object.

### Interleaved Chunk Transmissions

So we already know that each Bitcoin block is split into multiple FEC chunks and
that each chunk is sent on an independent UDP packet with some metadata
fields. The next important aspect is how we alternate between chunks of
different blocks. The strategy differs among the [three
streams](#satellite-transmissions) that are sent over the Blockstream Satellite
network.

Recall that Stream 2 refers to the transmission containing the past 24h of
blocks, and Stream 3 refers to the transmission carrying the full blockchain. In
both of them, the Tx node interleaves (alternates in time) the chunks of several
consecutive blocks. First, the Tx node groups several successive blocks in a
window of blocks. Then, it transmits a single chunk out of each block per
transmission turn.

For example, consider the hypothetical window of blocks that follows:

![Hypothetical window of blocks.](img/block_window.png)

The most natural approach for transmission would be to transmit Block 1
first. Then, transmit Block 2 entirely, and so on. However, this is not how the
Bitcoin Satellite transmitter works. Instead, the transmitter continuously
iterates over a window of blocks while transmitting a single chunk out of
each. The process becomes as follows:

![Time-interleaved transmission of FEC chunks from a window of blocks.](img/interleaved_tx.png)

On the first iteration, the transmission loop in this example sends one chunk
from each of the seven blocks. In the next iteration, it repeats the
process. More generally, it continues transmitting one FEC chunk out each of
each block in the window indefinitely. Eventually, when a block gets fully
transmitted, the node adds a new block to the Tx block window.  Thus, the window
keeps moving.

In the example illustrated above, the first block that would complete
transmission would be *Block 4*, given that this is the smallest block in the
window (it only has three chunks). Note that the FEC chunk size is fixed (of
1152 bytes) and it is the number of chunks that varies among blocks. While tiny
blocks can be split into very few fragments, large ones can use more than a
thousand chunks (sometimes up to two thousand chunks).

The primary motivation for the interleaved transmission approach is to protect
from error bursts and outages of the receiving end. The benefit of doing so is
better explained with an example.

Suppose that the transmitter sends a single chunk per second. Next, suppose this
transmitter is sending an FEC-encoded block composed of 250 FEC chunks, 50 of
which are redundant chunks (i.e., `y=250` and `x=200`). Finally, suppose that a
receiver suddenly experiences a complete satellite outage for 5 minutes (i.e.,
300 seconds). If the sender node did not interleave the chunks, the receiver
would miss 300 chunks, namely all the 250 pieces of the given block, including
the excess 50 fragments that were meant to provide extra protection. As a
result, the receiver would not be able to recover the referred block.

Now, contrast this with the case where the transmitter alternates between chunks
of 1000 consecutive blocks. The hypothetical transmitter that sends a single
chunk per second would take 1000 seconds to transmit a single fragment out of
each block in the 1000-block window. Consequently, if a receiver experiences a
5-minute outage, it loses a single chunk out of 300 distinct blocks, rather than
potentially 300 chunks from the same block. Finally, given that each block has
excess chunks (the example block has 50 excess chunks), the receiver can still
recover the data in this case. If the receiver misses one chunk of the
hypothetical block with 50 excess chunks, there are still 49 extra chunks to
back up the decoding process. In other words, the interleaved approach
distributes the chunk losses among many blocks.

The only drawback of the interleaved transmission approach is that it leads to
longer intervals to transport each block over the multicast-addressed UDP
streams. However, in the long term, the average block transmission speed is
equivalent. The interleaved approach takes longer to complete the transmission
of individual blocks because many blocks are effectively transported in
parallel.

The current configuration adopted by the Blockstream Satellite transmitter nodes
interleaves a window of 144 blocks at a time on [Stream
2](#satellite-transmissions) and 4000 blocks at a time on [Stream
3](#satellite-transmissions). The transmitters allocate 96 kbps for Stream 2 (on
[Channel 1](#satellite-transmissions)), such that they send one UDP packet (and
correspondingly one FEC chunk) in nearly every 100 milliseconds. As a result,
the transmitter can send one fragment out of each block in the 144-block
interleave window in `144 * 0.1 = 14.4` seconds. For Stream 3, the Tx nodes
allocate approximately 1.5 Mbps (on [Channel 2](#satellite-transmissions)), such
that they send one FEC chunk in roughly every 6.46 milliseconds. Ultimately, the
Tx nodes can send one fragment of each block in the 4000-block interleave window
within approximately `4000 * 6.46 = 25.8` seconds.

The table that follows summarizes the given numbers. Note the *window length*
refers to the window of blocks whose chunks are interleaved in time. The *window
cycle* refers to the time it takes to complete the transmission of a single
chunk out of all blocks in the window.

| Stream   | Peak Bitrate      | Chunk Interval  | Window Length | Window Cycle | Time to Complete a 1000-chunk Block |
|----------|-------------------|-----------------|---------------|--------------|-------------------------------------|
| 2        | 96 kbps           | 100 ms          | 144 blocks    | 14.4 secs    | 4h and 2 min                        |
| 3        | 1.5 Mbps          | 6.46 ms         | 4000 blocks   | 25.8 secs    | 7h and 10 min                       |

The above table also includes the transmission duration of a hypothetical block
composed of 1000 FEC chunks. Since the Tx node transmits a single chunk (out of
many blocks) per *window cycle*, the time it takes to complete a 1000 chunk
block is given by `1000 * window_cycle`.

More importantly, note that a block can take hours to complete. Besides, note
that the bitrates allocated to Stream 2 and 3 are not exclusive to them. Both
streams share their bitrates with [Stream 1](#satellite-transmissions). In other
words, both Streams 2 and 3 can be preempted by Stream 1 when a new block is
mined. In the end, the window cycle duration and the corresponding block
transmissions are even longer in practice. The actual window cycle and block
transmission duration are variable over time, as they depend on the variable
length of each new block arising within Stream 1.


### FEC Overhead and Protection from Satellite Outages

The key figure to extract from the FEC chunk interleaving configuration is the
outage protection that each stream provides. The Blockstream Satellite Tx nodes
send each FEC-encoded block with the following number of chunks:

```
y = 1.05*x + 60
```

That is, each block has at least 60 excess chunks (fixed) plus 5% excess chunks
(variable) based on the original number `x` of fragments (before FEC encoding).

Consider, for instance, the case mentioned previously of a block whose original
uncoded size yields `x=1000` chunks. The total number of FEC chunks sent in this
case is `y=1110`, meaning the sender adds `110` redundant fragments. Next, we
shall use this number to compute an example outage interval that the receivers
could tolerate.

We just mentioned that Stream 2 completes one iteration over the interleaved
transmission window in nearly `14.4` seconds and Stream 3 in `25.8`
seconds. This means that the Tx nodes send one FEC chunk out of each block in
the interleave window during this interval. Thus, a block that tolerates 110
chunk losses (i.e., it has 110 redundant chunks) could tolerate an outage
interval of `110 * 14.4 = 1584` seconds (approx. 26 min) on Stream 2. Similarly,
it could tolerate an outage of `110 * 25.8 = 2838` seconds (approx. 47 min) on
Stream 3. Other blocks of distinct lengths (i.e., with different values of `y`)
tolerate different outage intervals proportionally to their sizes.

The given configurations are not permanent. The Blockstream Satellite network
can update the number of blocks that are interleaved on each window (on Streams
2 and 3). In the future, the windows will increase to enhance the protection
from outages. Nevertheless, the number of blocks in each window also influence
the memory usage on the Rx end. The current configurations are a reasonable
tradeoff between the current memory consumption and the outage protection.

Lastly, note that [Stream 1](#satellite-transmissions) (which carries recently
mined blocks) does not interleave chunk transmissions. The rationale is that
Stream 1 focuses on transporting a single block (a new block in the chain) as
quickly as possible. Thus, the interleaved transmission approach does not apply
to it. Besides, Stream 1 benefits from extra redundancy, as explained later, so
it needs less protection that the blocks sent over Stream 2 and 3. Furthermore,
if a receiver fails to receive the new block sent over Stream 1, it can still
get the repetition of this block sent shortly afterward over Stream 2.

### Out-of-order Block Processing

Another essential element for achieving a reliable transport of blocks over
Bitcoin Satellite is the processing of out-of-order blocks. All blocks in the
[blockchain](https://en.bitcoin.it/wiki/Block_chain) have a number since the
[Genesis block](https://en.bitcoin.it/wiki/Genesis_block). This number is the
so-called [block height](https://developer.bitcoin.org/glossary.html). A block
is said to be *in order* when its height is equal to the previous block height
plus one. Otherwise, the block is out of order. For example, if the previously
received block has height `640299` and the node subsequently receives height
`640302`, the latter is out of order.

As explained earlier, [Stream 2 and Stream 3](#satellite-transmissions) send
several blocks in parallel (with time-interleaved FEC chunks). Hence, on a
window of blocks sent in parallel, the shorter blocks tend to complete
earlier. This means that the blocks are not received in sequence. This parallel
transmission feature is the first cause of blocks received out of order by a
Bitcoin Satellite Rx node.

Next, recall that [Stream 1](#satellite-transmissions) sends new blocks as they
arise in the p2p network. Therefore, Stream 1 always transmits the blocks in
sequence. The only exception is when there is a [chain
reorgnization](https://en.bitcoin.it/wiki/Chain_Reorganization).

Nevertheless, an Rx node can fail to receive a block transmitted by Stream 1,
and then wait for the repetition of this block sent later through Stream 2. When
this happens, the node may wait significantly (up to hours) for the repetition
of the missing block to complete via Stream 2. In the meantime, the node will
continue to receive new blocks via Stream 1. From this point on, all blocks
received via Stream 1 become effectively out-of-order blocks, because they are
on top of a block that is still missing. This is the second reason why blocks
can be received out of order.

Lastly, there is a third scenario where blocks become out of order. Recall that
Bitcoin Satellite propagates the entire blockchain through Stream 3. Thus, an Rx
node may start with an empty Bitcoin data directory and achieve the full
synchronization (namely the [initial block
download](https://bitcoin.org/en/full-node#initial-block-downloadibd)) while
disconnected from the internet. However, the problem is that when the Rx node is
launched, the Blockstream Satellite Tx node may be transmitting any block, not
necessarily the first block. Thus, the Rx node can start from any height within
the chain. As a result, the node receives the entire chain out of order until it
catches the chain's start.

To overcome the three referred scenarios, Bitcoin Satellite includes a mechanism
to save out-of-order blocks (OOOBs) on a dedicated database. Any block received
out of order via Blockstream Satellite (more specifically via the
`-udpmulticast` `bitcoind` option) is minimally validated. If it passes the
minimal validation test, it is stored on the OOOB database. Correspondingly,
whenever a block is processed in regular order, Bitcoin Satellite checks if the
subsequent blocks (to be placed on top of this block) are available on the OOOB
database. When they are available, the Bitcoin Satellite Rx node will process
these succeeding blocks immediately.

## Data Structures Used to Transport Blocks over Bitcoin Satellite

Before proceeding to the next topic, it is worth clarifying the data structures
that the Bitcoin Stellite Tx nodes send over multicast-addressed UDP streams.
For each block, the Tx node sends two distinct data structures (interchangeably
called *data objects*): the *header* and the *body* of a block. The Tx node
always transmits the header object first, then sends the body object. The two
objects are FEC-encoded separately. Correspondingly, the Rx node decodes the two
objects independently.

The header object is a structure that contains the ordinary [block
header](https://en.bitcoin.it/wiki/Block_hashing_algorithm), as well as
auxiliary information. More specifically, the header consists of a modified
version of the
[`cmpctblock`](https://github.com/bitcoin/bips/blob/master/bip-0152.mediawiki#cmpctblock)
message containing the [`HeaderAndShortIDs`
structure](https://github.com/bitcoin/bips/blob/master/bip-0152.mediawiki#headerandshortids). The
modified version is called `HeaderAndLengthShortTxIDs`.

Among other information, the [`HeaderAndShortIDs`
structure](https://github.com/bitcoin/bips/blob/master/bip-0152.mediawiki#headerandshortids)
has a field called `shortids`, which contains the [short transactions
IDs](https://en.bitcoin.it/wiki/Protocol_documentation#Short_transaction_ID) of
each transaction (txn) in the block. The modified message sent by the Bitcoin
Satellite Tx node (again, called `HeaderAndLengthShortTxIDs`) has the same
information and more. The noteworthy additional information is the field named
`txlens`, which consists of a list with the length of each txn in the
block. Thus, upon reception of the *header* message (containing the
`HeaderAndLengthShortTxIDs` structure), the Rx node becomes aware of both the ID
and length of each txn in the block that is yet to come.

The *body message* contains the actual txns of the block, i.e., the
`transactions` list from the [regular block
structure](https://en.bitcoin.it/wiki/Block). The entire list of txns is deemed
a single data object and split into multiple (up to thousands) of chunks. Then,
as [mentioned earlier](#fec-chunk-generation-and-decoding), the FEC encoder
post-processes all chunks and generates extra (redundant) chunks. In the end,
the body message is composed of `y` FEC chunks, with randomly defined chunk IDs.

The processing sequence on the Rx node is as follows. For each block, the node
starts by receiving the *header FEC chunks*. Once it has enough header chunks,
it decodes the header object. Then, with the header information (just decoded),
the node can prepare the block that is yet to come. With the header information,
it already knows the block header, the exact txns in the block, and their
lengths. Subsequently, the node receives the *body FEC chunks*. Once it has
enough body chunks, it decodes the body message. At this point, the node
completes the block information and processes the block as usual through Bitcoin
Core mechanisms.

## How Bitcoin Satellite Improves Block Transmission Speeds

Bitcoin Satellite provides a mechanism to speed up the transport of new blocks
recently mined in the p2p network. The scheme comes from [Bitcoin
FIBRE's](https://bitcoinfibre.org) implementation and is based on the
transmission of [mempool](https://en.bitcoin.it/wiki/Vocabulary#Memory_pool)
transactions (txns) over the UDP multicast streams.

Each Bitcoin block contains a series of txns. Hence, when the receiver has some
txns of the block ahead of time, it can fill portions of the block.  In the
context of FEC-encoded transmissions, such a receiver (possessing some txns of
the block) would be able to fill some FEC chunks of the block [*body
object*](#data-structures-used-to-transport-blocks-over-bitcoin-satellite)
before actually receiving the chunks.

So, in essence, the Bitcoin Satellite Tx nodes continuously send the mempool
txns that are more likely to enter new blocks (yet to be mined). More
specifically, as summarized in the table below, the Blockstream Satellite Tx
nodes send 3 mempool txns per second over [Channel 1](#satellite-transmissions)
and 10 mempool txns per second over [Channel 2](#satellite-transmissions). Thus,
satellite receivers worldwide continuously receive and store mempool txns, even
if they are connected only via satellite (i.e., disconnected from the internet).

| UDP Multicast Tx Channel | Txns per Second |
|--------------------------|-----------------|
| Channel 1 (96 kbps)      | 3               |
| Channel 2 (1.5 Mbps)     | 10              |

When a new block finally arises in the p2p network, the Tx node starts by
transmitting the [*header
object*](#data-structures-used-to-transport-blocks-over-bitcoin-satellite) of
this new block over [Stream 1](#satellite-transmissions). Once an Rx receives
and decodes the header object (containing the `HeaderAndLengthShortTxIDs`
structure), it can determine the exact memory layout of the block. That is, the
Rx node becomes aware of the txns and the space they occupy in the block.

So, when the Rx node receives and decodes the *header object* corresponding to a
new block, it immediately reserves memory space for the block *body object*
(containing the actual txns). Subsequently, it prefills all the txns that it
already has in its local mempool. As shown below, this implies that some body
FEC chunks become known in advance. The remaining FEC chunks containing parts of
txns that are not available locally yet become
[erasures](#erasure-fec-coding). In the end, when the Tx node starts to transmit
the body object (sent after the header), The Rx node may already know most of it
already. In this case, the Rx node only waits for a few remaining FEC chunks.

![Pre-filling of FEC chunks based on txns available on the local mempool.](img/txn_to_chunk_mapping.png)

Finally, recall that the [erasure coding FEC mechanism](#erasure-fec-coding) has
this special property that it can recover the original data out of any set of
`x` unique FEC-coded chunks. Since the Tx node sends FEC chunks with random FEC
IDs, it becomes very likely that every incoming chunk is a unique (new) chunk to
the Rx node. In the end, if the receiver prefills `z` FEC chunks based on the
local (mempool) txns, only `x-z` FEC chunks remain as erasures. Thus, the Rx
node only needs to acquire `x-z` chunks to complete the FEC decoding. This
mechanism provides a substantial reduction in the overall block transport
latency.

Furthermore, this mechanism results in extra redundancy (protection) on the
transport of new blocks over [Stream 1](#satellite-transmissions). If the Rx end
already has `z` chunks of a block and only needs `x - z` remaining chunks, while
the Tx end sends `y` FEC chunks, it means that all `y - (x - z)` chunks become
redundant. Recall that in Streams 2 and 3, each block has `y - x` redundant
chunks. Here, in contrast, on Stream 1, each block has `y - x + z` excess
chunks. For `z > 0`, this is a greater number of extra chunks.

Suppose, for instance, the case of a block with `x=1000` chunks (again, sent
with `y=1110` FEC chunks). If the Rx node can prefill `z=950` chunks out of
`x=1000`, it only needs to receive `50` remaining chunks. Recall the case of the
1.5 Mbps channel of the Blockstream Satellite network ([Channel
2](#satellite-transmissions)), which can transport one FEC chunk every 6.46
milliseconds. Through this channel, the latency that the Rx node experiences to
recover the full block reduces from `1110 * 6.46 = 7.17` seconds to `50 * 6.46 =
0.323` seconds (323 milliseconds). The latency reduction is even more
significant over [Channel 1](#satellite-transmissions) (with 96 kbps).

## Compressed Transactions

Another important feature of Bitcoin Satellite is that it uses a more efficient
representation of txns with compression. The Bitcoin Satellite Tx nodes send
FEC-encoded blocks with compressed txns. The Bitcoin Satellite Rx nodes, in
turn, decompress the txns after decoding a FEC block. Most txns are compressed
by around 20%, which results in significant savings on data transmissions.

## Monitoring a Bitcoin Satellite Rx Node

So the next question is how one can verify that a Bitcoin Satellite Rx node is
operating correctly. In general, you can check if the node is staying in sync
with the blockchain and receiving multicast-addressed UDP data via the satellite
receiver. You can check this based on the logs collected by the `debug.log` file
in your Bitcoin data directory (by default `~/.bitcoin`). However, there are a
few extra things you can do to monitor your node, explained next.

The explanation that follows applies to Bitcoin Satellite version 
`v0.19.1.0-g7b38d9fef67f4c05ee719126bccd7c71162e72ee`. You can check your version 
by executing command `bitcoind --version`. If you would like to update Bitcoin 
Satellite to the latest version, please refer to the instructions provided on
[blocksat-cli's documentation](https://github.com/Blockstream/satellite/blob/master/doc/quick-reference.md#5-bitcoin-satellite-setup).

### Monitoring the FEC decoding process

Bitcoin Satellite has an RPC command called `getchunkstats`, which provides
information regarding FEC decoding. You can run it like so:

```
bitcoin-cli getchunkstats
```

This command returns the number of blocks that are
being received [in parallel](#interleaved-chunk-transmissions) and the
corresponding number of chunks, as follows:

```
{
  "n_blks": 322,
  "n_chunks": 104637
}
```

Alternatively, when the block heights are already known, the command
returns also progress information concerning the block with minimum and maximum
heights among the blocks being received, as follows:

```
{
  "min_blk": {
    "height": 640064,
    "header_chunks": "22 / 22",
    "body_chunks": "251 / 930",
    "progress": "28.68%"
  },
  "max_blk": {
    "height": 640067,
    "header_chunks": "19 / 19",
    "body_chunks": "706 / 938",
    "progress": "75.76%"
  },
  "n_blks": 1650,
  "n_chunks": 623947
}
```

However, note that the Rx node first needs to decode the [header
object](#data-structures-used-to-transport-blocks-over-bitcoin-satellite) (with
the `HeaderAndLengthShortTxIDs` structure) to become aware of the incoming
block's height. Thus, often the call to `bitcoin-cli getchunkstats`  returns the
former result, containing only the number of blocks and chunks.

Furthermore, as soon as the node decodes the [header
object](#data-structures-used-to-transport-blocks-over-bitcoin-satellite), where it 
finds the block height information, it can check whether the block is needed or
already available locally. If the block is already available locally, the node 
stops processing the block. Further FEC chunks received for this block are not 
processed, to avoid unnecessary work.

Utimately, when the node is in sync with the blockchain and operating for a 
sufficiently  long interval,  command `getchunkstats` commonly returns zero blocks 
and chunks, as follows:

```
{
  "n_blks": 0,
  "n_chunks": 0
}
```

This is a valid result when all blocks being received over satellite are already 
available locally. However, as soon as the node starts to receive a new block (one 
that is not available locally yet), these counts become non-zero.

An alternative view can be obtained by running `getchunkstats` with argument
`0`, as follows:

```
bitcoin-cli getchunkstats 0
```

This command returns information from all the FEC-encoded blocks that are
currently partially received.

```
{
  "0035f332c7544c4d": {
    "header_chunks": "9 / 14",
    "body_chunks": "599 / 835",
    "progress": "71.61%"
  },
  "00418a9a3d82cde8": {
    "header_chunks": "19 / 20",
    "body_chunks": "498 / 812",
    "progress": "62.14%"
  },
  "00773ee8aee3efa6": {
    "header_chunks": "0 / 0",
    "body_chunks": "268 / 483",
    "progress": "0%"
  },
  ...
```

The key of each entry corresponds to the 64-bit prefix of the block hash. Each
entry shows the number of chunks received for the [*header* and the *body* FEC
objects](#data-structures-used-to-transport-blocks-over-bitcoin-satellite). When
the node has not received any chunk of the header or body of a block, the
returned count remains `0 / 0`, because the total number of chunks of the object
is still unknown. The progress percentage is determined based on both header and
body chunks.

### Monitoring the Txn Hit Ratio

To assess the [speed or latency gains on the reception of new
blocks](#how-bitcoin-satellite-improves-block-transmission-speeds), one can
verify the number of txns that are already available locally (in the mempool)
when a new block comes. This is the so-called *txn hit ratio*, namely the number
of txns already available locally, divided by the total number of txns in the
block. A similar metric is the *FEC chunk hit ratio*, which is the number of FEC
chunks prefilled based on local txns divided by the total number of FEC chunks
of the block. The higher these ratios, the better. A 100% FEC chunk hit ratio
would yield an immediate FEC decoding upon reception of the block header
message.

To monitor these ratios, you can run `bitcoind` with option `-debug=fec`, or add
this option to your `bitcoin.conf`, or even enable it in runtime by running the
following RPC command:

```
bitcoin-cli logging \[\"fec\"\]
```

Subsequently, you can monitor the logs at `debug.log` in your data directory (by
default `~/.bitcoin`). When a new block comes (i.e., near `UpdateTip: new best=`
logs on `debug.log`), you see logs such as the following, with varying txn hit
ratios:

```
UDP: Block [block hash] - Txns available: 1157/1165  Txn hit ratio: 0.993133
UDP: Block [block hash] - Chunk hit ratio: 0.962687
```

In this example, 1157 out of a total of 1165 txns were already available when
the new block came. Thus, the txn hit ratio was of `0.993133` and the
corresponding FEC chunk hit ratio was of `0.962687`. This is a very good result,
but not always achievable. If you are receiving the full 1.6 Mbps over
satellite, the chances of higher ratios are higher. In contrast, if you are
receiving only the 96 kbps stream, you can expect lower hit ratios.


### Observing Out-of-Order Block Receptions

As [explained earlier](#out-of-order-block-processing), Bitcoin Satellite deals
with blocks received out-of-order. You can monitor such out-of-order occurrences
by observing the logs at `debug.log` in your data directory (by default
`~/.bitcoin`). When the node processes blocks out of order, it prints logs such
as the following:

```
ERROR: AcceptBlockHeader: prev block not found
ERROR: ProcessNewBlock: AcceptBlock FAILED (prev-blk-not-found (code 0))
UDP: Failed to decode block [block hash]
Adding block [block hash] (height [block height]) to out-of-order disk cache
```

Later on, once the missing block comes, the out-of-order blocks (OOOBs) are
popped from the [OOOB database](#out-of-order-block-processing) and
processed. When this happens, the node prints logs such as the following:

```
UpdateTip: new best=[block hash] height=[block height] ...
Accepting deferred block [block hash] from out-of-order disk cache
```
