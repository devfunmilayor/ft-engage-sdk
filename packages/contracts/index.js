import { readFileSync } from 'node:fs';
import Ajv2020 from 'ajv/dist/2020.js';
import addFormats from 'ajv-formats';

const load = (name) =>
  JSON.parse(readFileSync(new URL(`./schemas/${name}.schema.json`, import.meta.url), 'utf8'));

const ajv = new Ajv2020.default({ allErrors: true, strict: true, allowUnionTypes: true });
addFormats.default(ajv);

for (const shared of ['chat_message', 'chat_conversation', 'chat_features', 'chat_badges', 'chat_session', 'chat_call_item', 'chat_history_item', 'chat_ticket_item']) ajv.addSchema(load(shared));
const inAppDesign = load('in_app_design');
ajv.addSchema(inAppDesign);

const compile = (name) => {
  const schema = load(name);
  const validate = ajv.getSchema(schema.$id) ?? ajv.compile(schema);
  return (value) => {
    const valid = validate(value);
    return valid
      ? { valid: true, errors: [] }
      : {
          valid: false,
          errors: (validate.errors ?? []).map((e) => `${e.instancePath || '/'} ${e.message}`),
        };
  };
};

export const validateEvent = compile('event');
export const validateRegister = compile('register');
export const validateBatch = compile('batch');
export const validateIdentify = compile('identify');
export const validateReplay = compile('replay');
export const validateUnlink = compile('unlink');
export const validateAttributionInstall = compile('attribution_install');
export const validateAttributionOpen = compile('attribution_open');
export const validateIssue = compile('issue');
export const validateReplayFrame = compile('replay_frame');
export const validateIntegrity = compile('integrity');
export const validateConsentRecord = compile('consent_record');
export const validateAppLook = compile('app_look');
export const validateSlotReport = compile('slot_report');
export const validateInboxAction = compile('inbox_action');
export const validateChatSessionRequest = compile('chat_session_request');
export const validateChatRating = compile('chat_rating');
export const validateChatSession = compile('chat_session');
export const validateChatSend = compile('chat_send');
export const validateChatMessage = compile('chat_message');
export const validateChatConversation = compile('chat_conversation');
export const validateChatEvent = compile('chat_event');
export const validateChatFeatures = compile('chat_features');
export const validateChatBadges = compile('chat_badges');
export const validateChatCallItem = compile('chat_call_item');
export const validateChatHistoryItem = compile('chat_history_item');
export const validateChatHistory = compile('chat_history');
export const validateChatCalls = compile('chat_calls');
export const validateChatCallsSeen = compile('chat_calls_seen');
export const validateChatCallsRemoved = compile('chat_calls_removed');
export const validateChatCallStart = compile('chat_call_start');
export const validateChatCallAction = compile('chat_call_action');
export const validateChatState = compile('chat_state');
export const validateChatOverview = compile('chat_overview');
export const validateChatReaction = compile('chat_reaction');
export const validateChatTicketItem = compile('chat_ticket_item');
export const validateChatTickets = compile('chat_tickets');
export const validateChatHelp = compile('chat_help');
export const validateChatMuteRequest = compile('chat_mute_request');
export const validateChatHelpArticle = compile('chat_help_article');
export const validateChatInbox = compile('chat_inbox');
export const validateChatInboxAction = compile('chat_inbox_action');
export const validateChatOk = compile('chat_ok');
export const validateChatTourRequest = compile('chat_tour_request');
export const validateChatTour = compile('chat_tour');
export const validateChatScreenRequest = compile('chat_screen_request');
export const validateInAppDesign = compile('in_app_design');
export const MAX_BATCH_SIZE = 50;
