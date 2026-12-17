'use strict';
window.sendPacket = packet => window.webkit.messageHandlers.twinpoint.postMessage(packet);
