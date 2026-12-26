import { readFileSync } from 'node:fs';
import Ajv2020 from 'ajv/dist/2020.js';
import addFormats from 'ajv-formats';

const load = (name) =>
  JSON.parse(readFileSync(new URL(`./schemas/${name}.schema.json`, import.meta.url), 'utf8'));

const ajv = new Ajv2020.default({ allErrors: true, strict: true, allowUnionTypes: true });
addFormats.default(ajv);

for (const shared of ['chat_message', 'chat_conversation']) ajv.addSchema(load(shared));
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
export const validateInAppDesign = compile('in_app_design');
export const MAX_BATCH_SIZE = 50;
