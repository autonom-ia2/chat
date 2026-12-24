// V2.3 — LOCAL message store for the "Copiloto Autonom.ia" chat widget.
//
// Self-contained reactive store (NOT a registered Vuex module, so it needs no change to
// store/index.js and stays update-safe). The thread is ephemeral and lives only while the
// widget is open. Records:
//   { id, message_type: 'user' | 'assistant', message: { content, reply_suggestion } }
// #3198 — a user record also carries what its bubble shows (GuideUserMessage): `texto`, the
// `anexos` sent with it and, for a voice note, `voz` (audio, transcription state). Files live in
// `arquivos` until the next send; the ready ones go with every question of the thread, like the Guia.
import { reactive, readonly, markRaw } from 'vue';
import { criarAnexosDaConversa } from './anexosDaConversa';
import { sortearPedido } from './sortearPedido';

const state = reactive({
  messages: [],
  arquivos: [],
});

let nextId = 1;

const anexos = criarAnexosDaConversa(state);

const revogar = url => {
  if (url) URL.revokeObjectURL(url);
};

// `content` goes to the backend history; `texto` is what the bubble shows. The files waiting in
// the field go with this message: the ready ones or, with `comTodos`, all of them.
const addUserMessage = (
  content,
  { texto = content, voz = null, comTodos = false } = {}
) => {
  const id = nextId;
  nextId += 1;
  state.messages.push({
    id,
    message_type: 'user',
    message: { content: voz ? '' : content },
    texto: voz ? '' : texto,
    idDoEnvio: sortearPedido(),
    anexos: anexos.levarAnexos(id, { todos: comTodos }),
    voz: voz
      ? {
          audio: markRaw(voz.audio),
          url: voz.url,
          duracao: voz.duracao || 0,
          estado: 'transcrevendo',
          texto: '',
          erro: '',
        }
      : null,
  });
  return state.messages[state.messages.length - 1];
};

// The voice note's transcription. Ready: the spoken text becomes the message content (what the
// agent reads in the history). `false` when the message is gone ("Novo assunto").
const marcarVoz = (id, estado, { texto = '', erro = '' } = {}) => {
  const registro = state.messages.find(m => m.id === id);
  if (!registro?.voz) return false;
  registro.voz.estado = estado;
  registro.voz.erro = erro;
  if (estado === 'pronta') {
    registro.voz.texto = texto;
    registro.message.content = texto;
  }
  return true;
};

const addAssistantMessage = ({ content, replySuggestion = false } = {}) => {
  const record = {
    id: nextId,
    message_type: 'assistant',
    message: { content, reply_suggestion: replySuggestion },
  };
  nextId += 1;
  state.messages.push(record);
  return record;
};

// #4189 — a resposta não veio. `perdida`: não se sabe se a pergunta chegou.
const addFalha = (content, { perguntaId, perdida }) => {
  state.messages.push({
    id: nextId,
    message_type: 'assistant',
    message: { content },
    falha: { perguntaId, perdida },
  });
  nextId += 1;
};

// "Tentar de novo": o aviso sai, e a pergunta é a mesma mensagem da tela. A que se perdeu
// leva o mesmo id, e volta a resposta que já saiu; a que o servidor não respondeu leva outro.
// -> a mensagem, ou `null` quando ela não existe mais.
const repetirPergunta = falhaId => {
  const indice = state.messages.findIndex(m => m.id === falhaId);
  const falha = state.messages[indice]?.falha;
  const registro = state.messages.find(m => m.id === falha?.perguntaId);
  if (!registro) return null;
  state.messages.splice(indice, 1);
  if (!falha.perdida) registro.idDoEnvio = sortearPedido();
  return registro;
};

const reset = () => {
  state.arquivos.forEach(item => revogar(item.previa));
  state.messages.forEach(item => revogar(item.voz?.url));
  state.messages.splice(0, state.messages.length);
  state.arquivos.splice(0, state.arquivos.length);
};

export const useAutonomiaCopilotStore = () => ({
  messages: readonly(state).messages,
  arquivos: readonly(state).arquivos,
  addUserMessage,
  marcarVoz,
  addAssistantMessage,
  addFalha,
  repetirPergunta,
  ...anexos,
  reset,
});

export default useAutonomiaCopilotStore;
