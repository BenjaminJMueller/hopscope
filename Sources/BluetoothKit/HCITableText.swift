import Foundation

// Namen und Parameter der HCI-Commands und Events (Core Specification, Vol 4, Part E).
// Zeilen: Hexcode, Tabulator, Name, Tabulator, Parameter, bei Commands noch Tabulator und Rückgabewerte.
// Fehlen Rückgabewerte, gilt „s Status“.
//
// Parameter, durch Semikolon getrennt: Typ[:Aufzählung][!] Name. „!“ heißt: auch in der Titelzeile zeigen.
//   h Connection Handle   a BD_ADDR   s Status   r Reason (Fehlercode)   c Class of Device
//   v Company ID   V HCI/LMP-Version   F:lmp, F:le Feature-Bits (8 Bytes)
//   uN xN iN Zahl mit N Bytes, dezimal, hexadezimal oder mit Vorzeichen   d1 dBm
//   tM/N Zeit: N Bytes in Einheiten von M Mikrosekunden
//   bN nN Rohbytes oder Text mit N Bytes, ohne N bis zum Ende
//   D AD-Strukturen bis zum Ende, D1 mit vorangestellter Länge   p Füllbytes am Ende
//   [ ... ] Wiederholung; die Anzahl steht im Feld davor. < ... ]: einmal je gesetztem Bit im Feld davor

enum HCITableText {
    static let commands: String = #"""
    0000	NOP
    0401	Inquiry	x3 LAP;t1280000/1 Inquiry Length;u1 Num Responses
    0402	Inquiry Cancel
    0403	Periodic Inquiry Mode	t1280000/2 Max Period Length;t1280000/2 Min Period Length;x3 LAP;t1280000/1 Inquiry Length;u1 Num Responses
    0404	Exit Periodic Inquiry Mode
    0405	Create Connection	a BD_ADDR;x2 Packet Type;u1:psr Page Scan Repetition Mode;u1 Reserved;x2 Clock Offset;u1:yn Allow Role Switch
    0406	Disconnect	h Connection Handle;r! Reason
    0407	Add SCO Connection	h Connection Handle;x2 Packet Type
    0408	Create Connection Cancel	a BD_ADDR	s Status;a BD_ADDR
    0409	Accept Connection Request	a BD_ADDR;u1:role Role
    040A	Reject Connection Request	a BD_ADDR;r! Reason
    040B	Link Key Request Reply	a BD_ADDR;b16 Link Key	s Status;a BD_ADDR
    040C	Link Key Request Negative Reply	a BD_ADDR	s Status;a BD_ADDR
    040D	PIN Code Request Reply	a BD_ADDR;u1 PIN Code Length;n16 PIN Code	s Status;a BD_ADDR
    040E	PIN Code Request Negative Reply	a BD_ADDR	s Status;a BD_ADDR
    040F	Change Connection Packet Type	h Connection Handle;x2 Packet Type
    0411	Authentication Requested	h Connection Handle
    0413	Set Connection Encryption	h Connection Handle;u1:en! Encryption Enable
    0415	Change Connection Link Key	h Connection Handle
    0417	Link Key Selection
    0419	Remote Name Request	a BD_ADDR;u1:psr Page Scan Repetition Mode;u1 Reserved;x2 Clock Offset
    041A	Remote Name Request Cancel	a BD_ADDR	s Status;a BD_ADDR
    041B	Read Remote Supported Features	h Connection Handle
    041C	Read Remote Extended Features	h Connection Handle;u1 Page Number
    041D	Read Remote Version Information	h Connection Handle
    041F	Read Clock Offset	h Connection Handle
    0420	Read LMP Handle	h Connection Handle	s Status;h Connection Handle;u1 LMP Handle;x4 Reserved
    0428	Setup Synchronous Connection	h Connection Handle;u4 Transmit Bandwidth;u4 Receive Bandwidth;t1000/2 Max Latency;x2 Voice Setting;u1:retx Retransmission Effort;x2 Packet Type
    0429	Accept Synchronous Connection Request	a BD_ADDR;u4 Transmit Bandwidth;u4 Receive Bandwidth;t1000/2 Max Latency;x2 Voice Setting;u1:retx Retransmission Effort;x2 Packet Type
    042A	Reject Synchronous Connection Request	a BD_ADDR;r! Reason
    042B	IO Capability Request Reply	a BD_ADDR;u1:io! IO Capability;u1:oob OOB Data Present;u1:auth! Authentication Requirements	s Status;a BD_ADDR
    042C	User Confirmation Request Reply	a BD_ADDR	s Status;a BD_ADDR
    042D	User Confirmation Request Negative Reply	a BD_ADDR	s Status;a BD_ADDR
    042E	User Passkey Request Reply	a BD_ADDR;u4 Numeric Value	s Status;a BD_ADDR
    042F	User Passkey Request Negative Reply	a BD_ADDR	s Status;a BD_ADDR
    0430	Remote OOB Data Request Reply	a BD_ADDR;b16 C;b16 R	s Status;a BD_ADDR
    0433	Remote OOB Data Request Negative Reply	a BD_ADDR	s Status;a BD_ADDR
    0434	IO Capability Request Negative Reply	a BD_ADDR;r! Reason	s Status;a BD_ADDR
    0435	Create Physical Link
    0436	Accept Physical Link
    0437	Disconnect Physical Link
    0438	Create Logical Link
    0439	Accept Logical Link
    043A	Disconnect Logical Link
    043B	Logical Link Cancel
    043C	Flow Spec Modify
    043D	Enhanced Setup Synchronous Connection	h Connection Handle;u4 Transmit Bandwidth;u4 Receive Bandwidth;x1:codec Transmit Coding Format;v Transmit Coding Format Company ID;x2 Transmit Coding Format Vendor Codec ID;x1:codec Receive Coding Format;v Receive Coding Format Company ID;x2 Receive Coding Format Vendor Codec ID;u2 Transmit Codec Frame Size;u2 Receive Codec Frame Size;u4 Input Bandwidth;u4 Output Bandwidth;x1:codec Input Coding Format;v Input Coding Format Company ID;x2 Input Coding Format Vendor Codec ID;x1:codec Output Coding Format;v Output Coding Format Company ID;x2 Output Coding Format Vendor Codec ID;u2 Input Coded Data Size;u2 Output Coded Data Size;u1:pcm Input PCM Data Format;u1:pcm Output PCM Data Format;u1 Input PCM Sample Payload MSB Position;u1 Output PCM Sample Payload MSB Position;u1:path Input Data Path;u1:path Output Data Path;u1 Input Transport Unit Size;u1 Output Transport Unit Size;t1000/2 Max Latency;x2 Packet Type;u1:retx Retransmission Effort
    043E	Enhanced Accept Synchronous Connection Request	a BD_ADDR;u4 Transmit Bandwidth;u4 Receive Bandwidth;x1:codec Transmit Coding Format;v Transmit Coding Format Company ID;x2 Transmit Coding Format Vendor Codec ID;x1:codec Receive Coding Format;v Receive Coding Format Company ID;x2 Receive Coding Format Vendor Codec ID;u2 Transmit Codec Frame Size;u2 Receive Codec Frame Size;u4 Input Bandwidth;u4 Output Bandwidth;x1:codec Input Coding Format;v Input Coding Format Company ID;x2 Input Coding Format Vendor Codec ID;x1:codec Output Coding Format;v Output Coding Format Company ID;x2 Output Coding Format Vendor Codec ID;u2 Input Coded Data Size;u2 Output Coded Data Size;u1:pcm Input PCM Data Format;u1:pcm Output PCM Data Format;u1 Input PCM Sample Payload MSB Position;u1 Output PCM Sample Payload MSB Position;u1:path Input Data Path;u1:path Output Data Path;u1 Input Transport Unit Size;u1 Output Transport Unit Size;t1000/2 Max Latency;x2 Packet Type;u1:retx Retransmission Effort
    043F	Truncated Page
    0440	Truncated Page Cancel
    0441	Set Connectionless Peripheral Broadcast
    0442	Set Connectionless Peripheral Broadcast Receive
    0443	Start Synchronization Train
    0444	Receive Synchronization Train
    0445	Remote OOB Extended Data Request Reply
    0801	Hold Mode	h Connection Handle;t625/2 Hold Mode Max Interval;t625/2 Hold Mode Min Interval
    0803	Sniff Mode	h Connection Handle;t625/2! Sniff Max Interval;t625/2! Sniff Min Interval;u2 Sniff Attempt;u2 Sniff Timeout
    0804	Exit Sniff Mode	h Connection Handle
    0805	Park Mode
    0806	Exit Park Mode
    0807	QoS Setup	h Connection Handle;x1 Flags;u1:svc Service Type;u4 Token Rate;u4 Peak Bandwidth;u4 Latency;u4 Delay Variation
    0809	Role Discovery	h Connection Handle	s Status;h Connection Handle;u1:role! Current Role
    080B	Switch Role	a BD_ADDR;u1:role! Role
    080C	Read Link Policy Settings	h Connection Handle	s Status;h Connection Handle;x2! Link Policy Settings
    080D	Write Link Policy Settings	h Connection Handle;x2! Link Policy Settings	s Status;h Connection Handle
    080E	Read Default Link Policy Settings		s Status;x2! Default Link Policy Settings
    080F	Write Default Link Policy Settings	x2! Default Link Policy Settings
    0810	Flow Specification	h Connection Handle;x1 Flags;u1:dir Flow Direction;u1:svc Service Type;u4 Token Rate;u4 Token Bucket Size;u4 Peak Bandwidth;u4 Access Latency
    0811	Sniff Subrating	h Connection Handle;t625/2 Max Latency;t625/2 Min Remote Timeout;t625/2 Min Local Timeout	s Status;h Connection Handle
    0C01	Set Event Mask	x8 Event Mask
    0C03	Reset
    0C05	Set Event Filter	u1:filter Filter Type;b Condition
    0C08	Flush	h Connection Handle	s Status;h Connection Handle
    0C09	Read PIN Type		s Status;u1:pin PIN Type
    0C0A	Write PIN Type	u1:pin PIN Type
    0C0B	Create New Unit Key
    0C0D	Read Stored Link Key	a BD_ADDR;u1:yn Read All	s Status;u2 Max Num Keys;u2 Num Keys Read
    0C11	Write Stored Link Key	u1 Num Keys To Write;[;a BD_ADDR;b16 Link Key;]	s Status;u1 Num Keys Written
    0C12	Delete Stored Link Key	a BD_ADDR;u1:yn Delete All	s Status;u2 Num Keys Deleted
    0C13	Write Local Name	n! Local Name
    0C14	Read Local Name		s Status;n! Local Name
    0C15	Read Connection Accept Timeout		s Status;t625/2 Connection Accept Timeout
    0C16	Write Connection Accept Timeout	t625/2 Connection Accept Timeout
    0C17	Read Page Timeout		s Status;t625/2 Page Timeout
    0C18	Write Page Timeout	t625/2 Page Timeout
    0C19	Read Scan Enable		s Status;u1:scan! Scan Enable
    0C1A	Write Scan Enable	u1:scan! Scan Enable
    0C1B	Read Page Scan Activity		s Status;t625/2 Page Scan Interval;t625/2 Page Scan Window
    0C1C	Write Page Scan Activity	t625/2 Page Scan Interval;t625/2 Page Scan Window
    0C1D	Read Inquiry Scan Activity		s Status;t625/2 Inquiry Scan Interval;t625/2 Inquiry Scan Window
    0C1E	Write Inquiry Scan Activity	t625/2 Inquiry Scan Interval;t625/2 Inquiry Scan Window
    0C1F	Read Authentication Enable		s Status;u1:en Authentication Enable
    0C20	Write Authentication Enable	u1:en Authentication Enable
    0C21	Read Encryption Mode
    0C22	Write Encryption Mode
    0C23	Read Class of Device		s Status;c! Class of Device
    0C24	Write Class of Device	c! Class of Device
    0C25	Read Voice Setting		s Status;x2 Voice Setting
    0C26	Write Voice Setting	x2 Voice Setting
    0C27	Read Automatic Flush Timeout	h Connection Handle	s Status;h Connection Handle;t625/2! Flush Timeout
    0C28	Write Automatic Flush Timeout	h Connection Handle;t625/2! Flush Timeout	s Status;h Connection Handle
    0C29	Read Num Broadcast Retransmissions		s Status;u1 Num Broadcast Retransmissions
    0C2A	Write Num Broadcast Retransmissions	u1 Num Broadcast Retransmissions
    0C2B	Read Hold Mode Activity		s Status;x1 Hold Mode Activity
    0C2C	Write Hold Mode Activity	x1 Hold Mode Activity
    0C2D	Read Transmit Power Level	h Connection Handle;u1:txtype Type	s Status;h Connection Handle;d1! TX Power Level
    0C2E	Read Synchronous Flow Control Enable		s Status;u1:en Synchronous Flow Control Enable
    0C2F	Write Synchronous Flow Control Enable	u1:en Synchronous Flow Control Enable
    0C31	Set Controller To Host Flow Control	u1:flow Flow Control Enable
    0C33	Host Buffer Size	u2 Host ACL Data Packet Length;u1 Host Synchronous Data Packet Length;u2 Host Total Num ACL Data Packets;u2 Host Total Num Synchronous Data Packets
    0C35	Host Number of Completed Packets	u1 Num Handles;[;h Connection Handle;u2! Host Num Completed Packets;]
    0C36	Read Link Supervision Timeout	h Connection Handle	s Status;h Connection Handle;t625/2! Link Supervision Timeout
    0C37	Write Link Supervision Timeout	h Connection Handle;t625/2! Link Supervision Timeout	s Status;h Connection Handle
    0C38	Read Number of Supported IAC		s Status;u1 Num Supported IAC
    0C39	Read Current IAC LAP		s Status;u1 Num Current IAC;[;x3 IAC LAP;]
    0C3A	Write Current IAC LAP	u1 Num Current IAC;[;x3 IAC LAP;]
    0C3B	Read Page Scan Period Mode
    0C3C	Write Page Scan Period Mode
    0C3D	Read Page Scan Mode
    0C3E	Write Page Scan Mode
    0C3F	Set AFH Host Channel Classification	b10 AFH Host Channel Classification
    0C42	Read Inquiry Scan Type		s Status;u1:stype Scan Type
    0C43	Write Inquiry Scan Type	u1:stype Scan Type
    0C44	Read Inquiry Mode		s Status;u1:inq Inquiry Mode
    0C45	Write Inquiry Mode	u1:inq Inquiry Mode
    0C46	Read Page Scan Type		s Status;u1:stype Page Scan Type
    0C47	Write Page Scan Type	u1:stype Page Scan Type
    0C48	Read AFH Channel Assessment Mode		s Status;u1:en AFH Channel Assessment Mode
    0C49	Write AFH Channel Assessment Mode	u1:en AFH Channel Assessment Mode
    0C51	Read Extended Inquiry Response		s Status;u1:yn FEC Required;D Extended Inquiry Response
    0C52	Write Extended Inquiry Response	u1:yn FEC Required;D Extended Inquiry Response
    0C53	Refresh Encryption Key	h Connection Handle
    0C55	Read Simple Pairing Mode		s Status;u1:en Simple Pairing Mode
    0C56	Write Simple Pairing Mode	u1:en Simple Pairing Mode
    0C57	Read Local OOB Data		s Status;b16 C;b16 R
    0C58	Read Inquiry Response Transmit Power Level		s Status;d1! TX Power
    0C59	Write Inquiry Transmit Power Level	d1! TX Power
    0C5A	Read Default Erroneous Data Reporting		s Status;u1:en Erroneous Data Reporting
    0C5B	Write Default Erroneous Data Reporting	u1:en Erroneous Data Reporting
    0C5F	Enhanced Flush	h Connection Handle;u1 Packet Type
    0C60	Send Keypress Notification	a BD_ADDR;u1:keyp! Notification Type	s Status;a BD_ADDR
    0C61	Read Logical Link Accept Timeout
    0C62	Write Logical Link Accept Timeout
    0C63	Set Event Mask Page 2	x8 Event Mask Page 2
    0C64	Read Location Data
    0C65	Write Location Data
    0C66	Read Flow Control Mode
    0C67	Write Flow Control Mode
    0C68	Read Enhanced Transmit Power Level
    0C69	Read Best Effort Flush Timeout
    0C6A	Write Best Effort Flush Timeout
    0C6B	Short Range Mode
    0C6C	Read LE Host Supported		s Status;u1:en LE Supported Host;u1 Unused
    0C6D	Write LE Host Supported	u1:en LE Supported Host;u1 Unused
    0C6E	Set MWS Channel Parameters
    0C6F	Set External Frame Configuration
    0C70	Set MWS Signaling
    0C71	Set MWS Transport Layer
    0C72	Set MWS Scan Frequency Table
    0C73	Set MWS Pattern Configuration
    0C74	Set Reserved LT_ADDR
    0C75	Delete Reserved LT_ADDR
    0C76	Set Connectionless Peripheral Broadcast Data
    0C77	Read Synchronization Train Parameters
    0C78	Write Synchronization Train Parameters
    0C79	Read Secure Connections Host Support		s Status;u1:en! Secure Connections Host Support
    0C7A	Write Secure Connections Host Support	u1:en! Secure Connections Host Support
    0C7B	Read Authenticated Payload Timeout	h Connection Handle	s Status;h Connection Handle;t10000/2! Authenticated Payload Timeout
    0C7C	Write Authenticated Payload Timeout	h Connection Handle;t10000/2! Authenticated Payload Timeout	s Status;h Connection Handle
    0C7D	Read Local OOB Extended Data		s Status;b16 C 192;b16 R 192;b16 C 256;b16 R 256
    0C7E	Read Extended Page Timeout		s Status;t625/2 Extended Page Timeout
    0C7F	Write Extended Page Timeout	t625/2 Extended Page Timeout
    0C80	Read Extended Inquiry Length
    0C81	Write Extended Inquiry Length
    0C82	Set Ecosystem Base Interval
    0C83	Configure Data Path	u1:pdir Data Path Direction;u1:path Data Path ID;u1 Vendor Specific Config Length;b Vendor Specific Config
    0C84	Set Min Encryption Key Size	u1! Min Encryption Key Size
    1001	Read Local Version Information		s Status;V! HCI Version;x2 HCI Subversion;V! LMP Version;v! Company Identifier;x2 LMP Subversion
    1002	Read Local Supported Commands		s Status;b64 Supported Commands
    1003	Read Local Supported Features		s Status;F:lmp LMP Features
    1004	Read Local Extended Features	u1 Page Number	s Status;u1! Page Number;u1 Max Page Number;x8 Extended LMP Features
    1005	Read Buffer Size		s Status;u2! ACL Data Packet Length;u1 Synchronous Data Packet Length;u2! Total Num ACL Data Packets;u2 Total Num Synchronous Data Packets
    1007	Read Country Code
    1009	Read BD_ADDR		s Status;a BD_ADDR
    100A	Read Data Block Size		s Status;u2 Max ACL Data Packet Length;u2 Data Block Length;u2 Total Num Data Blocks
    100B	Read Local Supported Codecs		s Status;u1 Num Supported Standard Codecs;[;x1:codec Standard Codec ID;];u1 Num Supported Vendor Specific Codecs;[;v Company ID;x2 Vendor Codec ID;]
    100C	Read Local Simple Pairing Options		s Status;x1 Simple Pairing Options;u1 Max Encryption Key Size
    100D	Read Local Supported Codecs [v2]		s Status;u1 Num Supported Standard Codecs;[;x1:codec Standard Codec ID;x1 Standard Codec Transport;];u1 Num Supported Vendor Specific Codecs;[;v Company ID;x2 Vendor Codec ID;x1 Vendor Codec Transport;]
    100E	Read Local Supported Codec Capabilities
    100F	Read Local Supported Controller Delay
    1010	Read Local Supported Commands [v2]		s Status;b251 Supported Commands
    1401	Read Failed Contact Counter	h Connection Handle	s Status;h Connection Handle;u2! Failed Contact Counter
    1402	Reset Failed Contact Counter	h Connection Handle	s Status;h Connection Handle
    1403	Read Link Quality	h Connection Handle	s Status;h Connection Handle;u1! Link Quality
    1405	Read RSSI	h Connection Handle	s Status;h Connection Handle;d1! RSSI
    1406	Read AFH Channel Map	h Connection Handle	s Status;h Connection Handle;u1:en AFH Mode;b10 AFH Channel Map
    1407	Read Clock	h Connection Handle;u1:clock Which Clock	s Status;h Connection Handle;x4! Clock;u2 Accuracy
    1408	Read Encryption Key Size	h Connection Handle	s Status;h Connection Handle;u1! Key Size
    1409	Read Local AMP Info
    140A	Read Local AMP Assoc
    140B	Write Remote AMP Assoc
    140C	Get MWS Transport Layer Configuration
    140D	Set Triggered Clock Capture
    1801	Read Loopback Mode		s Status;u1:loop Loopback Mode
    1802	Write Loopback Mode	u1:loop Loopback Mode
    1803	Enable Device Under Test Mode
    1804	Write Simple Pairing Debug Mode	u1:en Simple Pairing Debug Mode
    1807	Enable AMP Receiver Reports
    1808	AMP Test End
    1809	AMP Test
    180A	Write Secure Connections Test Mode	h Connection Handle;u1:en DM1 ACL-U Mode;u1 eSCO Loopback Mode	s Status;h Connection Handle
    2001	LE Set Event Mask	x8 LE Event Mask
    2002	LE Read Buffer Size		s Status;u2! LE ACL Data Packet Length;u1! Total Num LE ACL Data Packets
    2003	LE Read Local Supported Features		s Status;F:le LE Features
    2005	LE Set Random Address	a Random Address
    2006	LE Set Advertising Parameters	t625/2! Advertising Interval Min;t625/2 Advertising Interval Max;u1:adv Advertising Type;u1:own Own Address Type;u1:addr Peer Address Type;a Peer Address;x1 Advertising Channel Map;u1 Advertising Filter Policy
    2007	LE Read Advertising Physical Channel Tx Power		s Status;d1! TX Power Level
    2008	LE Set Advertising Data	D1 Advertising Data;p
    2009	LE Set Scan Response Data	D1 Scan Response Data;p
    200A	LE Set Advertising Enable	u1:en! Advertising Enable
    200B	LE Set Scan Parameters	u1:ltype LE Scan Type;t625/2! LE Scan Interval;t625/2! LE Scan Window;u1:own Own Address Type;u1 Scanning Filter Policy
    200C	LE Set Scan Enable	u1:en! LE Scan Enable;u1:en Filter Duplicates
    200D	LE Create Connection	t625/2 LE Scan Interval;t625/2 LE Scan Window;u1:yn Use Filter Accept List;u1:addr Peer Address Type;a Peer Address;u1:own Own Address Type;t1250/2! Connection Interval Min;t1250/2! Connection Interval Max;u2 Max Latency;t10000/2 Supervision Timeout;t625/2 Min CE Length;t625/2 Max CE Length
    200E	LE Create Connection Cancel
    200F	LE Read Filter Accept List Size		s Status;u1! Filter Accept List Size
    2010	LE Clear Filter Accept List
    2011	LE Add Device To Filter Accept List	u1:addr Address Type;a Address
    2012	LE Remove Device From Filter Accept List	u1:addr Address Type;a Address
    2013	LE Connection Update	h Connection Handle;t1250/2! Connection Interval Min;t1250/2! Connection Interval Max;u2 Max Latency;t10000/2 Supervision Timeout;t625/2 Min CE Length;t625/2 Max CE Length
    2014	LE Set Host Channel Classification	b5 Channel Map
    2015	LE Read Channel Map	h Connection Handle	s Status;h Connection Handle;b5 Channel Map
    2016	LE Read Remote Features	h Connection Handle
    2017	LE Encrypt	b16 Key;b16 Plaintext Data	s Status;b16 Encrypted Data
    2018	LE Rand		s Status;x8 Random Number
    2019	LE Enable Encryption	h Connection Handle;x8 Random Number;x2 Encrypted Diversifier;b16 Long Term Key
    201A	LE Long Term Key Request Reply	h Connection Handle;b16 Long Term Key	s Status;h Connection Handle
    201B	LE Long Term Key Request Negative Reply	h Connection Handle	s Status;h Connection Handle
    201C	LE Read Supported States		s Status;x8 LE States
    201D	LE Receiver Test	u1 RX Channel
    201E	LE Transmitter Test	u1 TX Channel;u1 Test Data Length;u1 Packet Payload
    201F	LE Test End		s Status;u2! Num Packets
    2020	LE Remote Connection Parameter Request Reply	h Connection Handle;t1250/2! Connection Interval Min;t1250/2! Connection Interval Max;u2 Max Latency;t10000/2 Supervision Timeout;t625/2 Min CE Length;t625/2 Max CE Length	s Status;h Connection Handle
    2021	LE Remote Connection Parameter Request Negative Reply	h Connection Handle;r! Reason	s Status;h Connection Handle
    2022	LE Set Data Length	h Connection Handle;u2! TX Octets;u2! TX Time	s Status;h Connection Handle
    2023	LE Read Suggested Default Data Length		s Status;u2! Suggested Max TX Octets;u2! Suggested Max TX Time
    2024	LE Write Suggested Default Data Length	u2! Suggested Max TX Octets;u2! Suggested Max TX Time
    2025	LE Read Local P-256 Public Key
    2026	LE Generate DHKey	b32 Key X Coordinate;b32 Key Y Coordinate
    2027	LE Add Device to Resolving List	u1:addr Peer Identity Address Type;a Peer Identity Address;b16 Peer IRK;b16 Local IRK
    2028	LE Remove Device From Resolving List	u1:addr Peer Identity Address Type;a Peer Identity Address
    2029	LE Clear Resolving List
    202A	LE Read Resolving List Size		s Status;u1! Resolving List Size
    202B	LE Read Peer Resolvable Address	u1:addr Peer Identity Address Type;a Peer Identity Address	s Status;a Resolvable Address
    202C	LE Read Local Resolvable Address	u1:addr Peer Identity Address Type;a Peer Identity Address	s Status;a Resolvable Address
    202D	LE Set Address Resolution Enable	u1:en! Address Resolution Enable
    202E	LE Set Resolvable Private Address Timeout	t1000000/2! RPA Timeout
    202F	LE Read Maximum Data Length		s Status;u2! Supported Max TX Octets;u2 Supported Max TX Time;u2! Supported Max RX Octets;u2 Supported Max RX Time
    2030	LE Read PHY	h Connection Handle	s Status;h Connection Handle;u1:phy! TX PHY;u1:phy! RX PHY
    2031	LE Set Default PHY	x1 All PHYs;x1 TX PHYs;x1 RX PHYs
    2032	LE Set PHY	h Connection Handle;x1 All PHYs;x1! TX PHYs;x1! RX PHYs;x2 PHY Options
    2033	LE Receiver Test [v2]	u1 RX Channel;u1:phy PHY;u1 Modulation Index
    2034	LE Transmitter Test [v2]	u1 TX Channel;u1 Test Data Length;u1 Packet Payload;u1 PHY
    2035	LE Set Advertising Set Random Address	x1 Advertising Handle;a Random Address
    2036	LE Set Extended Advertising Parameters	x1! Advertising Handle;x2 Advertising Event Properties;t625/3! Primary Advertising Interval Min;t625/3 Primary Advertising Interval Max;x1 Primary Advertising Channel Map;u1:own Own Address Type;u1:addr Peer Address Type;a Peer Address;u1 Advertising Filter Policy;d1 Advertising TX Power;u1:phy Primary Advertising PHY;u1 Secondary Advertising Max Skip;u1:phy Secondary Advertising PHY;u1 Advertising SID;u1:en Scan Request Notification Enable	s Status;d1! Selected TX Power
    2037	LE Set Extended Advertising Data	x1! Advertising Handle;u1:oper Operation;u1 Fragment Preference;D1 Advertising Data;p
    2038	LE Set Extended Scan Response Data	x1! Advertising Handle;u1:oper Operation;u1 Fragment Preference;D1 Scan Response Data;p
    2039	LE Set Extended Advertising Enable	u1:en! Enable;u1 Num Sets;[;x1 Advertising Handle;t10000/2 Duration;u1 Max Extended Advertising Events;]
    203A	LE Read Maximum Advertising Data Length		s Status;u2! Max Advertising Data Length
    203B	LE Read Number of Supported Advertising Sets		s Status;u1! Num Supported Advertising Sets
    203C	LE Remove Advertising Set	x1! Advertising Handle
    203D	LE Clear Advertising Sets
    203E	LE Set Periodic Advertising Parameters	x1! Advertising Handle;t1250/2 Periodic Advertising Interval Min;t1250/2 Periodic Advertising Interval Max;x2 Periodic Advertising Properties
    203F	LE Set Periodic Advertising Data	x1! Advertising Handle;u1:oper Operation;D1 Advertising Data;p
    2040	LE Set Periodic Advertising Enable	u1:en! Enable;x1! Advertising Handle
    2041	LE Set Extended Scan Parameters	u1:own Own Address Type;u1 Scanning Filter Policy;x1! Scanning PHYs;<;u1:ltype Scan Type;t625/2! Scan Interval;t625/2! Scan Window;]
    2042	LE Set Extended Scan Enable	u1:en! Enable;u1 Filter Duplicates;t10000/2 Duration;t1280000/2 Period
    2043	LE Extended Create Connection	u1:yn Use Filter Accept List;u1:own Own Address Type;u1:addr Peer Address Type;a Peer Address;x1! Initiating PHYs;<;t625/2 Scan Interval;t625/2 Scan Window;t1250/2! Connection Interval Min;t1250/2! Connection Interval Max;u2 Max Latency;t10000/2 Supervision Timeout;t625/2 Min CE Length;t625/2 Max CE Length;]
    2044	LE Periodic Advertising Create Sync	x1 Options;u1 Advertising SID;u1:addr Advertiser Address Type;a Advertiser Address;u2 Skip;t10000/2 Sync Timeout;x1 Sync CTE Type
    2045	LE Periodic Advertising Create Sync Cancel
    2046	LE Periodic Advertising Terminate Sync	x2! Sync Handle
    2047	LE Add Device To Periodic Advertiser List	u1:addr Advertiser Address Type;a Advertiser Address;u1 Advertising SID
    2048	LE Remove Device From Periodic Advertiser List	u1:addr Advertiser Address Type;a Advertiser Address;u1 Advertising SID
    2049	LE Clear Periodic Advertiser List
    204A	LE Read Periodic Advertiser List Size		s Status;u1! Periodic Advertiser List Size
    204B	LE Read Transmit Power		s Status;d1! Min TX Power;d1! Max TX Power
    204C	LE Read RF Path Compensation		s Status;i2 RF TX Path Compensation Value;i2 RF RX Path Compensation Value
    204D	LE Write RF Path Compensation	i2 RF TX Path Compensation Value;i2 RF RX Path Compensation Value
    204E	LE Set Privacy Mode	u1:addr Peer Identity Address Type;a Peer Identity Address;u1:priv! Privacy Mode
    204F	LE Receiver Test [v3]
    2050	LE Transmitter Test [v3]
    2051	LE Set Connectionless CTE Transmit Parameters
    2052	LE Set Connectionless CTE Transmit Enable
    2053	LE Set Connectionless IQ Sampling Enable
    2054	LE Set Connection CTE Receive Parameters
    2055	LE Set Connection CTE Transmit Parameters
    2056	LE Connection CTE Request Enable
    2057	LE Connection CTE Response Enable
    2058	LE Read Antenna Information
    2059	LE Set Periodic Advertising Receive Enable
    205A	LE Periodic Advertising Sync Transfer	h Connection Handle;x2 Service Data;x2 Sync Handle	s Status;h Connection Handle
    205B	LE Periodic Advertising Set Info Transfer	h Connection Handle;x2 Service Data;x1 Advertising Handle	s Status;h Connection Handle
    205C	LE Set Periodic Advertising Sync Transfer Parameters
    205D	LE Set Default Periodic Advertising Sync Transfer Parameters
    205E	LE Generate DHKey [v2]
    205F	LE Modify Sleep Clock Accuracy	u1 Action
    2060	LE Read Buffer Size [v2]		s Status;u2! LE ACL Data Packet Length;u1! Total Num LE ACL Data Packets;u2! ISO Data Packet Length;u1! Total Num ISO Data Packets
    2061	LE Read ISO Tx Sync	h Connection Handle	s Status;h Connection Handle;u2 Packet Sequence Number;x4 TX Time Stamp;u3 Time Offset
    2062	LE Set CIG Parameters	u1! CIG ID;u3 SDU Interval C To P;u3 SDU Interval P To C;u1:sca Worst Case SCA;u1 Packing;u1 Framing;t1000/2 Max Transport Latency C To P;t1000/2 Max Transport Latency P To C;u1 CIS Count;[;u1 CIS ID;u2 Max SDU C To P;u2 Max SDU P To C;x1 PHY C To P;x1 PHY P To C;u1 RTN C To P;u1 RTN P To C;]	s Status;u1! CIG ID;u1 CIS Count;[;h Connection Handle;]
    2063	LE Set CIG Parameters Test
    2064	LE Create CIS	u1 CIS Count;[;h CIS Connection Handle;h ACL Connection Handle;]
    2065	LE Remove CIG	u1! CIG ID	s Status;u1! CIG ID
    2066	LE Accept CIS Request	h Connection Handle
    2067	LE Reject CIS Request	h Connection Handle;r! Reason	s Status;h Connection Handle
    2068	LE Create BIG	x1! BIG Handle;x1 Advertising Handle;u1! Num BIS;u3 SDU Interval;u2 Max SDU;t1000/2 Max Transport Latency;u1 RTN;x1 PHY;u1 Packing;u1 Framing;u1:yn Encryption;b16 Broadcast Code
    2069	LE Create BIG Test
    206A	LE Terminate BIG	x1! BIG Handle;r! Reason
    206B	LE BIG Create Sync	x1! BIG Handle;x2 Sync Handle;u1:yn Encryption;b16 Broadcast Code;u1 MSE;t10000/2 BIG Sync Timeout;u1 Num BIS;[;u1 BIS;]
    206C	LE BIG Terminate Sync	x1! BIG Handle	s Status;x1! BIG Handle
    206D	LE Request Peer SCA	h Connection Handle
    206E	LE Setup ISO Data Path	h Connection Handle;u1:pdir! Data Path Direction;u1:path Data Path ID;x1:codec Codec ID;v Codec ID Company ID;x2 Codec ID Vendor Codec ID;u3 Controller Delay;u1 Codec Configuration Length;b Codec Configuration	s Status;h Connection Handle
    206F	LE Remove ISO Data Path	h Connection Handle;x1 Data Path Direction	s Status;h Connection Handle
    2070	LE ISO Transmit Test
    2071	LE ISO Receive Test
    2072	LE ISO Read Test Counters
    2073	LE ISO Test End
    2074	LE Set Host Feature	u1 Bit Number;u1 Bit Value
    2075	LE Read ISO Link Quality	h Connection Handle	s Status;h Connection Handle;u4 TX Unacked Packets;u4 TX Flushed Packets;u4 TX Last Subevent Packets;u4 Retransmitted Packets;u4 CRC Error Packets;u4 RX Unreceived Packets;u4 Duplicate Packets
    2076	LE Enhanced Read Transmit Power Level	h Connection Handle;u1:phy2 PHY	s Status;h Connection Handle;u1:phy2 PHY;d1! Current TX Power Level;d1 Max TX Power Level
    2077	LE Read Remote Transmit Power Level	h Connection Handle;u1:phy2 PHY
    2078	LE Set Path Loss Reporting Parameters	h Connection Handle;u1 High Threshold;u1 High Hysteresis;u1 Low Threshold;u1 Low Hysteresis;u2 Min Time Spent	s Status;h Connection Handle
    2079	LE Set Path Loss Reporting Enable	h Connection Handle;u1:en! Enable	s Status;h Connection Handle
    207A	LE Set Transmit Power Reporting Enable	h Connection Handle;u1:en Local Enable;u1:en Remote Enable	s Status;h Connection Handle
    207B	LE Transmitter Test [v4]
    207C	LE Set Data Related Address Changes
    207D	LE Set Default Subrate	u2 Subrate Min;u2 Subrate Max;u2 Max Latency;u2 Continuation Number;t10000/2 Supervision Timeout
    207E	LE Subrate Request	h Connection Handle;u2 Subrate Min;u2 Subrate Max;u2 Max Latency;u2 Continuation Number;t10000/2 Supervision Timeout
    207F	LE Set Extended Advertising Parameters [v2]	x1! Advertising Handle;x2 Advertising Event Properties;t625/3! Primary Advertising Interval Min;t625/3 Primary Advertising Interval Max;x1 Primary Advertising Channel Map;u1:own Own Address Type;u1:addr Peer Address Type;a Peer Address;u1 Advertising Filter Policy;d1 Advertising TX Power;u1:phy Primary Advertising PHY;u1 Secondary Advertising Max Skip;u1:phy Secondary Advertising PHY;u1 Advertising SID;u1:en Scan Request Notification Enable;x1 Primary Advertising PHY Options;x1 Secondary Advertising PHY Options	s Status;d1! Selected TX Power
    2080	LE Set Decision Data
    2081	LE Set Decision Instructions
    2082	LE Set Periodic Advertising Subevent Data
    2083	LE Set Periodic Advertising Response Data
    2084	LE Set Periodic Sync Subevent
    2085	LE Extended Create Connection [v2]
    2086	LE Set Periodic Advertising Parameters [v2]
    2087	LE Read All Local Supported Features
    2088	LE Read All Remote Features
    2089	LE CS Read Local Supported Capabilities
    208A	LE CS Read Remote Supported Capabilities
    208B	LE CS Write Cached Remote Supported Capabilities
    208C	LE CS Security Enable
    208D	LE CS Set Default Settings
    208E	LE CS Read Remote FAE Table
    208F	LE CS Write Cached Remote FAE Table
    2090	LE CS Create Config
    2091	LE CS Remove Config
    2092	LE CS Set Channel Classification
    2093	LE CS Set Procedure Parameters
    2094	LE CS Procedure Enable
    2095	LE CS Test
    2096	LE CS Test End
    2097	LE Set Host Feature [v2]
    2098	LE Add Device To Monitored Advertisers List
    2099	LE Remove Device From Monitored Advertisers List
    209A	LE Clear Monitored Advertisers List
    209B	LE Read Monitored Advertisers List Size
    209C	LE Enable Monitored Advertisers
    209D	LE Frame Space Update
    209E	LE Set Resolvable Private Address Timeout [v2]
    209F	LE Enable UTP OTA Mode
    20A0	LE UTP Send
    20A1	LE Connection Rate Request
    20A2	LE Set Default Rate Parameters
    20A3	LE Read Minimum Supported Connection Interval
    20A4	LE Set Event Mask [v2]
    20A5	LE CS Read Local Supported Capabilities [v2]
    20A6	LE CS Write Cached Remote Supported Capabilities [v2]
    20A7	LE CS Set Security Requirements
    20A8	LE CS Set Default Security Requirements
    """#

    static let events: String = #"""
    01	Inquiry Complete	s Status
    02	Inquiry Result	u1 Num Responses;[;a BD_ADDR;u1:psr Page Scan Repetition Mode;x2 Reserved;c! Class of Device;x2 Clock Offset;]
    03	Connection Complete	s Status;h Connection Handle;a BD_ADDR;u1:link! Link Type;u1:en Encryption Enabled
    04	Connection Request	a BD_ADDR;c! Class of Device;u1:link! Link Type
    05	Disconnection Complete	s Status;h Connection Handle;r! Reason
    06	Authentication Complete	s Status;h Connection Handle
    07	Remote Name Request Complete	s Status;a BD_ADDR;n! Remote Name
    08	Encryption Change	s Status;h Connection Handle;u1:enc! Encryption Enabled
    09	Change Connection Link Key Complete	s Status;h Connection Handle
    0A	Link Key Type Changed	s Status;h Connection Handle;u1 Key Flag
    0B	Read Remote Supported Features Complete	s Status;h Connection Handle;F:lmp LMP Features
    0C	Read Remote Version Information Complete	s Status;h Connection Handle;V! Version;v! Company Identifier;x2 Subversion
    0D	QoS Setup Complete	s Status;h Connection Handle;x1 Flags;u1:svc Service Type;u4 Token Rate;u4 Peak Bandwidth;u4 Latency;u4 Delay Variation
    0E	Command Complete
    0F	Command Status
    10	Hardware Error	x1! Hardware Code
    11	Flush Occurred	h Connection Handle
    12	Role Change	s Status;a BD_ADDR;u1:role! New Role
    13	Number Of Completed Packets	u1 Num Handles;[;h Connection Handle;u2! Num Completed Packets;]
    14	Mode Change	s Status;h Connection Handle;u1:mode! Current Mode;t625/2! Interval
    15	Return Link Keys	u1 Num Keys;[;a BD_ADDR;b16 Link Key;]
    16	PIN Code Request	a BD_ADDR
    17	Link Key Request	a BD_ADDR
    18	Link Key Notification	a BD_ADDR;b16 Link Key;u1:key! Key Type
    19	Loopback Command
    1A	Data Buffer Overflow	u1:link! Link Type
    1B	Max Slots Change	h Connection Handle;u1! LMP Max Slots
    1C	Read Clock Offset Complete	s Status;h Connection Handle;x2 Clock Offset
    1D	Connection Packet Type Changed	s Status;h Connection Handle;x2 Packet Type
    1E	QoS Violation	h Connection Handle
    1F	Page Scan Mode Change
    20	Page Scan Repetition Mode Change	a BD_ADDR;u1:psr Page Scan Repetition Mode
    21	Flow Specification Complete	s Status;h Connection Handle;x1 Flags;u1:dir Flow Direction;u1:svc Service Type;u4 Token Rate;u4 Token Bucket Size;u4 Peak Bandwidth;u4 Access Latency
    22	Inquiry Result with RSSI	u1 Num Responses;[;a BD_ADDR;u1:psr Page Scan Repetition Mode;x1 Reserved;c! Class of Device;x2 Clock Offset;d1! RSSI;]
    23	Read Remote Extended Features Complete	s Status;h Connection Handle;u1! Page Number;u1 Max Page Number;x8 Extended LMP Features
    2C	Synchronous Connection Complete	s Status;h Connection Handle;a BD_ADDR;u1:link! Link Type;t625/1 Transmission Interval;t625/1 Retransmission Window;u2 RX Packet Length;u2 TX Packet Length;u1:air! Air Mode
    2D	Synchronous Connection Changed	s Status;h Connection Handle;t625/1 Transmission Interval;t625/1 Retransmission Window;u2 RX Packet Length;u2 TX Packet Length
    2E	Sniff Subrating	s Status;h Connection Handle;t625/2 Max TX Latency;t625/2 Max RX Latency;t625/2 Min Remote Timeout;t625/2 Min Local Timeout
    2F	Extended Inquiry Result	u1 Num Responses;a BD_ADDR;u1:psr Page Scan Repetition Mode;x1 Reserved;c! Class of Device;x2 Clock Offset;d1! RSSI;D Extended Inquiry Response
    30	Encryption Key Refresh Complete	s Status;h Connection Handle
    31	IO Capability Request	a BD_ADDR
    32	IO Capability Response	a BD_ADDR;u1:io! IO Capability;u1:oob OOB Data Present;u1:auth! Authentication Requirements
    33	User Confirmation Request	a BD_ADDR;u4! Numeric Value
    34	User Passkey Request	a BD_ADDR
    35	Remote OOB Data Request	a BD_ADDR
    36	Simple Pairing Complete	s Status;a BD_ADDR
    38	Link Supervision Timeout Changed	h Connection Handle;t625/2! Link Supervision Timeout
    39	Enhanced Flush Complete	h Connection Handle
    3B	User Passkey Notification	a BD_ADDR;u4! Passkey
    3C	Keypress Notification	a BD_ADDR;u1:keyp! Notification Type
    3D	Remote Host Supported Features Notification	a BD_ADDR;F:lmp Remote Host Supported Features
    3E	LE Meta Event
    40	Physical Link Complete
    41	Channel Selected
    42	Disconnect Physical Link Complete
    43	Physical Link Loss Early Warning
    44	Physical Link Recovery
    45	Logical Link Complete
    46	Disconnect Logical Link Complete
    47	Flow Spec Modify Complete
    48	Number Of Completed Data Blocks
    49	AMP Start Test
    4A	AMP Test End
    4B	AMP Receiver Report
    4C	Short Range Mode Change Complete
    4D	AMP Status Change
    4E	Triggered Clock Capture
    4F	Synchronization Train Complete
    50	Synchronization Train Received
    51	Connectionless Peripheral Broadcast Receive
    52	Connectionless Peripheral Broadcast Timeout
    53	Truncated Page Complete
    54	Peripheral Page Response Timeout
    55	Connectionless Peripheral Broadcast Channel Map Change
    56	Inquiry Response Notification
    57	Authenticated Payload Timeout Expired	h Connection Handle
    58	SAM Status Change
    59	Encryption Change [v2]	s Status;h Connection Handle;u1:enc! Encryption Enabled;u1! Encryption Key Size
    FE	Bluetooth Logo Testing
    FF	Vendor Specific Event
    """#

    static let leEvents: String = #"""
    01	LE Connection Complete	s Status;h Connection Handle;u1:role! Role;u1:addr Peer Address Type;a Peer Address;t1250/2! Connection Interval;u2! Peripheral Latency;t10000/2! Supervision Timeout;u1:sca Central Clock Accuracy
    02	LE Advertising Report	u1 Num Reports;[;u1:advr Event Type;u1:addr Address Type;a Address;D1 Data;d1! RSSI;]
    03	LE Connection Update Complete	s Status;h Connection Handle;t1250/2! Connection Interval;u2! Peripheral Latency;t10000/2! Supervision Timeout
    04	LE Read Remote Features Complete	s Status;h Connection Handle;F:le LE Features
    05	LE Long Term Key Request	h Connection Handle;x8 Random Number;x2 Encrypted Diversifier
    06	LE Remote Connection Parameter Request	h Connection Handle;t1250/2! Interval Min;t1250/2! Interval Max;u2 Max Latency;t10000/2 Timeout
    07	LE Data Length Change	h Connection Handle;u2! Max TX Octets;u2 Max TX Time;u2! Max RX Octets;u2 Max RX Time
    08	LE Read Local P-256 Public Key Complete	s Status;b32 Key X Coordinate;b32 Key Y Coordinate
    09	LE Generate DHKey Complete	s Status;b32 DH Key
    0A	LE Enhanced Connection Complete	s Status;h Connection Handle;u1:role! Role;u1:addr Peer Address Type;a Peer Address;a Local Resolvable Private Address;a Peer Resolvable Private Address;t1250/2! Connection Interval;u2! Peripheral Latency;t10000/2! Supervision Timeout;u1:sca Central Clock Accuracy
    0B	LE Direct Advertising Report	u1 Num Reports;[;u1:advr Event Type;u1:addr Address Type;a Address;u1:addr Direct Address Type;a Direct Address;d1! RSSI;]
    0C	LE PHY Update Complete	s Status;h Connection Handle;u1:phy! TX PHY;u1:phy! RX PHY
    0D	LE Extended Advertising Report	u1 Num Reports;[;x2 Event Type;u1:addr Address Type;a Address;u1:phy Primary PHY;u1:phy Secondary PHY;u1 Advertising SID;d1 TX Power;d1! RSSI;t1250/2 Periodic Advertising Interval;u1:addr Direct Address Type;a Direct Address;D1 Data;]
    0E	LE Periodic Advertising Sync Established	s Status;x2! Sync Handle;u1 Advertising SID;u1:addr Advertiser Address Type;a Advertiser Address;u1:phy Advertiser PHY;t1250/2 Periodic Advertising Interval;u1:sca Advertiser Clock Accuracy
    0F	LE Periodic Advertising Report	x2! Sync Handle;d1 TX Power;d1! RSSI;x1 CTE Type;u1 Data Status;D1 Data
    10	LE Periodic Advertising Sync Lost	x2! Sync Handle
    11	LE Scan Timeout
    12	LE Advertising Set Terminated	s Status;x1! Advertising Handle;h Connection Handle;u1 Num Completed Extended Advertising Events
    13	LE Scan Request Received	x1! Advertising Handle;u1:addr Scanner Address Type;a Scanner Address
    14	LE Channel Selection Algorithm	h Connection Handle;u1:csa! Channel Selection Algorithm
    15	LE Connectionless IQ Report
    16	LE Connection IQ Report
    17	LE CTE Request Failed
    18	LE Periodic Advertising Sync Transfer Received	s Status;h Connection Handle;x2 Service Data;x2 Sync Handle;u1 Advertising SID;u1:addr Advertiser Address Type;a Advertiser Address;u1:phy Advertiser PHY;t1250/2 Periodic Advertising Interval;u1:sca Advertiser Clock Accuracy
    19	LE CIS Established	s Status;h Connection Handle;u3 CIG Sync Delay;u3 CIS Sync Delay;u3 Transport Latency C To P;u3 Transport Latency P To C;u1:phy PHY C To P;u1:phy PHY P To C;u1 NSE;u1 BN C To P;u1 BN P To C;u1 FT C To P;u1 FT P To C;u2 Max PDU C To P;u2 Max PDU P To C;t1250/2! ISO Interval
    1A	LE CIS Request	h ACL Connection Handle;h CIS Connection Handle;u1 CIG ID;u1 CIS ID
    1B	LE Create BIG Complete	s Status;x1! BIG Handle;u3 BIG Sync Delay;u3 Transport Latency BIG;u1:phy PHY;u1 NSE;u1 BN;u1 PTO;u1 IRC;u2 Max PDU;t1250/2 ISO Interval;u1 Num BIS;[;h Connection Handle;]
    1C	LE Terminate BIG Complete	x1! BIG Handle;r! Reason
    1D	LE BIG Sync Established	s Status;x1! BIG Handle;u3 Transport Latency BIG;u1 NSE;u1 BN;u1 PTO;u1 IRC;u2 Max PDU;t1250/2 ISO Interval;u1 Num BIS;[;h Connection Handle;]
    1E	LE BIG Sync Lost	x1! BIG Handle;r! Reason
    1F	LE Request Peer SCA Complete	s Status;h Connection Handle;u1:sca! Peer Clock Accuracy
    20	LE Path Loss Threshold	h Connection Handle;u1! Current Path Loss;u1:zone Zone Entered
    21	LE Transmit Power Reporting	s Status;h Connection Handle;u1 Reason;u1:phy2 PHY;d1! TX Power Level;x1 TX Power Level Flag;i1 Delta
    22	LE BIGInfo Advertising Report	x2! Sync Handle;u1 Num BIS;u1 NSE;t1250/2 ISO Interval;u1 BN;u1 PTO;u1 IRC;u2 Max PDU;u3 SDU Interval;u2 Max SDU;u1:phy PHY;u1 Framing;u1:yn Encryption
    23	LE Subrate Change	s Status;h Connection Handle;u2! Subrate Factor;u2 Peripheral Latency;u2 Continuation Number;t10000/2 Supervision Timeout
    24	LE Periodic Advertising Sync Established [v2]
    25	LE Periodic Advertising Report [v2]
    26	LE Periodic Advertising Sync Transfer Received [v2]
    27	LE Periodic Advertising Subevent Data Request
    28	LE Periodic Advertising Response Report
    29	LE Enhanced Connection Complete [v2]	s Status;h Connection Handle;u1:role! Role;u1:addr Peer Address Type;a Peer Address;a Local Resolvable Private Address;a Peer Resolvable Private Address;t1250/2! Connection Interval;u2! Peripheral Latency;t10000/2! Supervision Timeout;u1:sca Central Clock Accuracy;x1 Advertising Handle;x2 Sync Handle
    2A	LE CIS Established [v2]	s Status;h Connection Handle;u3 CIG Sync Delay;u3 CIS Sync Delay;u3 Transport Latency C To P;u3 Transport Latency P To C;u1:phy PHY C To P;u1:phy PHY P To C;u1 NSE;u1 BN C To P;u1 BN P To C;u1 FT C To P;u1 FT P To C;u2 Max PDU C To P;u2 Max PDU P To C;t1250/2! ISO Interval;u3 Sub Interval;u2 Max SDU C To P;u2 Max SDU P To C;u3 SDU Interval C To P;u3 SDU Interval P To C;u1 Framing
    2B	LE Read All Remote Features Complete
    2C	LE CS Read Remote Supported Capabilities Complete
    2D	LE CS Read Remote FAE Table Complete
    2E	LE CS Security Enable Complete
    2F	LE CS Config Complete
    30	LE CS Procedure Enable Complete
    31	LE CS Subevent Result
    32	LE CS Subevent Result Continue
    33	LE CS Test End Complete
    34	LE Monitored Advertisers Report
    35	LE Frame Space Update Complete
    36	LE UTP Receive
    37	LE Connection Rate Change
    38	LE CS Read Remote Supported Capabilities Complete [v2]
    """#

    // Name, Tabulator, Hexwert=Bedeutung
    static let enumerations: String = #"""
    en	0=Disabled|1=Enabled
    yn	0=No|1=Yes
    role	0=Central|1=Peripheral
    psr	0=R0|1=R1|2=R2
    link	0=SCO|1=ACL|2=eSCO
    addr	0=Public|1=Random|2=Public Identity|3=Random Identity|FE=Random, not resolved|FF=Anonymous
    own	0=Public|1=Random|2=Resolvable or Public|3=Resolvable or Random
    adv	0=Connectable and scannable undirected|1=Connectable directed, high duty cycle|2=Scannable undirected|3=Non-connectable undirected|4=Connectable directed, low duty cycle
    advr	0=ADV_IND|1=ADV_DIRECT_IND|2=ADV_SCAN_IND|3=ADV_NONCONN_IND|4=SCAN_RSP
    scan	0=No Scans|1=Inquiry Scan|2=Page Scan|3=Inquiry and Page Scan
    phy	0=None|1=LE 1M|2=LE 2M|3=LE Coded
    phy2	1=LE 1M|2=LE 2M|3=LE Coded (S=8)|4=LE Coded (S=2)
    io	0=DisplayOnly|1=DisplayYesNo|2=KeyboardOnly|3=NoInputNoOutput|4=KeyboardDisplay
    oob	0=Not Present|1=P-192|2=P-256|3=P-192 and P-256
    auth	0=MITM Not Required, No Bonding|1=MITM Required, No Bonding|2=MITM Not Required, Dedicated Bonding|3=MITM Required, Dedicated Bonding|4=MITM Not Required, General Bonding|5=MITM Required, General Bonding
    enc	0=Off|1=On (E0 for BR/EDR, AES-CCM for LE)|2=On (AES-CCM for BR/EDR)
    mode	0=Active|1=Hold|2=Sniff|3=Park
    key	0=Combination|1=Local Unit|2=Remote Unit|3=Debug Combination|4=Unauthenticated P-192|5=Authenticated P-192|6=Changed Combination|7=Unauthenticated P-256|8=Authenticated P-256
    air	0=u-law|1=A-law|2=CVSD|3=Transparent Data
    codec	0=u-law|1=A-law|2=CVSD|3=Transparent|4=Linear PCM|5=mSBC|6=LC3|7=G.729A|FF=Vendor Specific
    pcm	0=Not applicable|1=1's complement|2=2's complement|3=Sign-magnitude|4=Unsigned
    path	0=HCI
    pdir	0=Input (Host to Controller)|1=Output (Controller to Host)
    retx	0=No Retransmission|1=Optimize Power|2=Optimize Link Quality|FF=Don't care
    svc	0=No Traffic|1=Best Effort|2=Guaranteed
    dir	0=Outgoing|1=Incoming
    filter	0=Clear All Filters|1=Inquiry Result|2=Connection Setup
    pin	0=Variable|1=Fixed
    txtype	0=Current|1=Maximum
    flow	0=Off|1=ACL only|2=Synchronous only|3=ACL and Synchronous
    stype	0=Standard|1=Interlaced
    inq	0=Standard|1=With RSSI|2=RSSI or Extended
    keyp	0=Passkey entry started|1=Digit entered|2=Digit erased|3=Cleared|4=Passkey entry completed
    clock	0=Local Clock|1=Piconet Clock
    loop	0=None|1=Local|2=Remote
    ltype	0=Passive|1=Active
    oper	0=Intermediate fragment|1=First fragment|2=Last fragment|3=Complete|4=Unchanged
    priv	0=Network Privacy|1=Device Privacy
    sca	0=251 to 500 ppm|1=151 to 250 ppm|2=101 to 150 ppm|3=76 to 100 ppm|4=51 to 75 ppm|5=31 to 50 ppm|6=21 to 30 ppm|7=0 to 20 ppm
    csa	0=#1|1=#2
    zone	0=Low|1=Middle|2=High
    """#
}
