// #3669 — "No seu site": o código que vai no site e a mensagem que leva o código a quem cuida dele.
// #3753 — o botão do chat (canto, jeito e texto) fica no canal, e o código vai sem ele: o chat do site lê do servidor.
// A tela de antes guardava a escolha só neste navegador (LocalStorage) e a escrevia no código. Se a escolha guardada aqui
// é outra que a do canal, a tela oferece usá-la uma vez (o site pode estar com ela no código); depois, esquece.
import { LOCAL_STORAGE_KEYS } from 'dashboard/constants/localStorage';
import { LocalStorage } from 'shared/helpers/localStorage';

export const BOTAO_PADRAO = {
  position: 'right',
  type: 'standard',
  launcherTitle: '',
};

const chaveDoBotao = idDoCanal =>
  `${LOCAL_STORAGE_KEYS.WIDGET_BUILDER}${idDoCanal}`;

// O botão como o canal guarda (o mesmo formato do window.chatwootSettings).
export const botaoDoCanal = inbox => ({
  position: inbox.bubble_position === 'left' ? 'left' : 'right',
  type:
    inbox.bubble_type === 'expanded_bubble' ? 'expanded_bubble' : 'standard',
  launcherTitle: inbox.launcher_title || '',
});

// O texto só aparece no botão com texto: no redondo, um texto guardado não muda nada.
export const mesmoBotao = (um, outro) =>
  um.position === outro.position &&
  um.type === outro.type &&
  (um.type !== 'expanded_bubble' ||
    (um.launcherTitle || '').trim() === (outro.launcherTitle || '').trim());

// O que este navegador guardou para o canal, ou null.
export const lerBotaoDoNavegador = idDoCanal => {
  const guardado = LocalStorage.get(chaveDoBotao(idDoCanal));
  if (!guardado || typeof guardado !== 'object') return null;
  return botaoDoCanal({
    bubble_position: guardado.position,
    bubble_type: guardado.type,
    launcher_title: guardado.launcherTitle,
  });
};

export const esquecerBotaoDoNavegador = idDoCanal =>
  LocalStorage.remove(chaveDoBotao(idDoCanal));

export const linkDoEmail = ({ para, assunto, corpo }) =>
  `mailto:${para.trim()}?subject=${encodeURIComponent(assunto)}&body=${encodeURIComponent(corpo)}`;

// O WhatsApp de quem manda abre com a mensagem escrita, sem número: a pessoa escolhe o contato lá e só toca em Enviar.
export const linkDoWhatsapp = texto =>
  `https://wa.me/?text=${encodeURIComponent(texto)}`;

// #3687 — o chat do site avisa o servidor quando carrega numa página (no máximo uma vez a cada dez minutos). Passados
// estes dias sem visita, a tela não afirma mais que o chat está lá: pede para abrir o site e conferir.
export const DIAS_SEM_VISITA = 7;
const UM_DIA = 24 * 60 * 60 * 1000;

// { estado: 'nunca' } | { estado: 'visto' | 'faz_tempo', site: 'loja.com.br', quando: Date }. Nunca visto quer dizer
// "ainda não sabemos": o sinal começou a contar agora, e um site com o código pode só não ter tido visita.
export const vistoNoSite = (inbox, agora = Date.now()) => {
  if (!inbox.site_last_seen_at) return { estado: 'nunca' };
  const quando = new Date(inbox.site_last_seen_at * 1000);
  let site = inbox.site_last_seen_origin || '';
  try {
    site = new URL(site).host;
  } catch {
    // Fica como veio do servidor.
  }
  const dias = Math.floor((agora - quando) / UM_DIA);
  const estado = dias >= DIAS_SEM_VISITA ? 'faz_tempo' : 'visto';
  return { estado, site, quando, dias };
};

// 'HOJE' | 'ONTEM' | 'DIA': o dia da visita, no relógio de quem olha.
export const diaDaVisita = (quando, agora = new Date()) => {
  if (quando.toDateString() === agora.toDateString()) return 'HOJE';
  const ontem = new Date(agora);
  ontem.setDate(agora.getDate() - 1);
  return quando.toDateString() === ontem.toDateString() ? 'ONTEM' : 'DIA';
};
