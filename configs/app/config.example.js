/**
 * Edumeet App Configuration
 *
 * The configuration documentation is available also:
 * - in the app/README.md file in the source tree
 */

// eslint-disable-next-line
var config = {
	// If ability to log in is enabled.
	loginEnabled: true,

	managementUrl: "https://edumeet.example.com/mgmt",

	// The SIP gateway for room systems, if one serves this installation: /sip-signin
	// then lets a person sign in on their phone for a room system in a call.
	// Needs loginEnabled and managementUrl.
	// sipGatewayUrl: "https://sip.example.com",

	// The development server listening port.
	developmentPort: 8000,

	// The production server listening port.
	productionPort: 443,

};
