// #3669 — "No seu site": o código que vai no site e a mensagem que leva o código a quem cuida dele.
// Onde fica o botão, o jeito do botão e o texto dele não ficam no servidor (#3753): vão escritos no próprio código, como
// na tela de sempre (Widget.vue), e ficam guardados neste navegador. Mudou algum deles, o código a colar muda junto.
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import { LocalStorage } from 'shared/helpers/localStorage';
import { soDigitosDoTelefone } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';

export const BOTAO_PADRAO = {
  position: 'right',
  type: 'standard',
  launcherTitle: '',
};

const chaveDoBotao = idDoCanal =>
  `${LOCAL_STORAGE_KEYS.WIDGET_BUILDER}${idDoCanal}`;

export const lerBotao = idDoCanal => ({
  ...BOTAO_PADRAO,
  ...(LocalStorage.get(chaveDoBotao(idDoCanal)) || {}),
});

export const guardarBotao = (idDoCanal, botao) =>
  LocalStorage.set(chaveDoBotao(idDoCanal), botao);

// O mesmo encaixe do Widget.vue: as opções do botão entram logo depois de "<script>" (13 caracteres com a quebra de linha
// e o recuo do servidor). `linhaDasOpcoes` é o texto já traduzido de INBOX_MGMT.WIDGET_BUILDER.SCRIPT_SETTINGS.
export const codigoComBotao = (script, linhaDasOpcoes) => {
  if (!script) return '';
  return script.substring(0, 13) + linhaDasOpcoes + script.substring(13);
};

export const linkDoEmail = ({ para, assunto, corpo }) =>
  `mailto:${para.trim()}?subject=${encodeURIComponent(assunto)}&body=${encodeURIComponent(corpo)}`;

// O WhatsApp de quem manda abre a conversa com quem cuida do site, com a mensagem escrita; a pessoa só toca em Enviar.
export const linkDoWhatsapp = ({ numero, texto }) =>
  `https://wa.me/${soDigitosDoTelefone(numero)}?text=${encodeURIComponent(texto)}`;
