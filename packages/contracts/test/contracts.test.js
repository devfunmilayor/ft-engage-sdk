import test from 'node:test';
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import {
  validateEvent,
  validateChatFeatures,
  validateChatBadges,
  validateChatCallItem,
  validateChatHistoryItem,
  validateChatHistory,
  validateChatCalls,
  validateChatCallsSeen,
  validateChatCallsRemoved,
  validateChatCallStart,
  validateChatCallAction,
  validateChatState,
  validateChatOverview,
  validateChatReaction,
  validateChatTicketItem,
  validateChatTickets,
  validateChatInbox,
  validateChatInboxAction,
  validateChatOk,
  validateChatTourRequest,
  validateChatTour,
  validateChatScreenRequest,
  validateRegister,
  validateBatch,
  validateIdentify,
  validateReplay,
  validateUnlink,
  validateAttributionInstall,
  validateAttributionOpen,
  validateIssue,
  validateReplayFrame,
  validateIntegrity,
  validateConsentRecord,
  validateInboxAction,
  validateChatSessionRequest,
  validateChatRating,
  validateChatSession,
  validateChatSend,
  validateChatMessage,
  validateChatConversation,
  validateChatEvent,
  validateInAppDesign,
  validateAppLook,
  validateSlotReport,
  MAX_BATCH_SIZE,
} from '../index.js';

const fixtures = (kind) => {
  const dir = new URL(`../fixtures/${kind}/`, import.meta.url);
  return readdirSync(dir).map((file) => ({
    file,
    value: JSON.parse(readFileSync(new URL(file, dir), 'utf8')),
  }));
};

const MESSENGER = {
  chatfeatures: validateChatFeatures,
  chatbadges: validateChatBadges,
  chatcallitem: validateChatCallItem,
  chathistoryitem: validateChatHistoryItem,
  chathistory: validateChatHistory,
  chatcalls: validateChatCalls,
  chatcallsseen: validateChatCallsSeen,
  chatcallsremoved: validateChatCallsRemoved,
  chatcallstart: validateChatCallStart,
  chatcallaction: validateChatCallAction,
  chatstate: validateChatState,
  chatoverview: validateChatOverview,
  chatreaction: validateChatReaction,
  chatticketitem: validateChatTicketItem,
  chattickets: validateChatTickets,
  chatinbox: validateChatInbox,
  chatinboxaction: validateChatInboxAction,
  chatok: validateChatOk,
  chattourrequest: validateChatTourRequest,
  chattour: validateChatTour,
  chatscreenrequest: validateChatScreenRequest,
  chatsession: validateChatSession,
  chatmessage: validateChatMessage,
  chatevent: validateChatEvent,
};

const validatorFor = (file) => {
  const messenger = MESSENGER[file.split('-')[0]];
  if (messenger && file.includes('-')) return messenger;
  if (file.startsWith('event_')) return validateEvent;
  if (file.startsWith('register_')) return validateRegister;
  if (file.startsWith('identify_')) return validateIdentify;
  if (file.startsWith('replay_')) return validateReplay;
  if (file.startsWith('unlink_')) return validateUnlink;
  if (file.startsWith('attributioninstall_')) return validateAttributionInstall;
  if (file.startsWith('attributionopen_')) return validateAttributionOpen;
  if (file.startsWith('issue_')) return validateIssue;
  if (file.startsWith('replayframe_')) return validateReplayFrame;
  if (file.startsWith('integrity_')) return validateIntegrity;
  if (file.startsWith('consentrecord_')) return validateConsentRecord;
  if (file.startsWith('inboxaction_')) return validateInboxAction;
  if (file.startsWith('chatsessionrequest_')) return validateChatSessionRequest;
  if (file.startsWith('chatrating_')) return validateChatRating;
  if (file.startsWith('chatsession_')) return validateChatSession;
  if (file.startsWith('chatsend_')) return validateChatSend;
  if (file.startsWith('chatmessage_')) return validateChatMessage;
  if (file.startsWith('chatconversation_')) return validateChatConversation;
  if (file.startsWith('chatevent_')) return validateChatEvent;
  if (file.startsWith('inappdesign_')) return validateInAppDesign;
  if (file.startsWith('applook_')) return validateAppLook;
  if (file.startsWith('slotreport_')) return validateSlotReport;
  return validateBatch;
};

for (const { file, value } of fixtures('valid')) {
  test(`valid fixture passes: ${file}`, () => {
    const result = validatorFor(file)(value);
    assert.deepEqual(result.errors, []);
    assert.equal(result.valid, true);
  });
}

for (const { file, value } of fixtures('invalid')) {
  test(`invalid fixture is rejected: ${file}`, () => {
    const result = validatorFor(file)(value);
    assert.equal(result.valid, false);
    assert.ok(result.errors.length > 0);
  });
}

test('every financial-looking key token is rejected', () => {
  const tokens = ['amount', 'fee', 'fees', 'rate', 'price', 'balance', 'revenue', 'volume', 'usd', 'total'];
  for (const token of tokens) {
    for (const key of [token, `sent_${token}`, `${token}_value`, `a_${token}_b`]) {
      const event = {
        eventId: 'evt_00000010',
        name: 'x.y',
        installId: 'inst_00000001',
        at: '2026-11-22T10:00:00Z',
        props: { [key]: 1 },
      };
      assert.equal(validateEvent(event).valid, false, `key ${key} must be rejected`);
    }
  }
});

test('keys that merely contain a token inside a word are allowed', () => {
  for (const key of ['migrated', 'feedback', 'separate', 'unit_name']) {
    const event = {
      eventId: 'evt_00000011',
      name: 'x.y',
      installId: 'inst_00000001',
      at: '2026-11-22T10:00:00Z',
      props: { [key]: 'ok' },
    };
    assert.equal(validateEvent(event).valid, true, `key ${key} should be allowed`);
  }
});

test('batch size limit is enforced by the envelope', () => {
  const events = Array.from({ length: MAX_BATCH_SIZE + 1 }, () => ({}));
  assert.equal(validateBatch({ events }).valid, false);
  assert.equal(validateBatch({ events: events.slice(0, MAX_BATCH_SIZE) }).valid, true);
});
