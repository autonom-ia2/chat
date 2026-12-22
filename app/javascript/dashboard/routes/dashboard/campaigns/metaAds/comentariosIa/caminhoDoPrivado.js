// "Só quem me segue": a pessoa comenta, toca no botão, segue e recebe. Os textos do caminho começam prontos, no idioma
// da tela, e o dono muda se quiser. O botão da mensagem final abre um link do dono.
export const DIRETO = 'direct';
export const SO_SEGUIDOR = 'followers';
// Todo mundo que pede recebe, com um convite para seguir: nada é exigido.
export const CONVITE = 'invite';
// Os limites da mensagem com botão da Meta, em letras: o nome do botão e o texto (Crm::EntregaDoPrivado no servidor).
export const BOTAO_LIMIT = 20;
export const TEXTO_COM_BOTAO_LIMIT = 640;
// A resposta no comentário e o convite: uma frase curta.
export const FRASE_LIMIT = 120;
export const longoParaBotao = texto =>
  [...texto.trim()].length > TEXTO_COM_BOTAO_LIMIT;
export const TEXTOS = [
  'opening',
  'opening_button',
  'ask',
  'ask_button',
  'not_yet',
];

const LINK_LIMIT = 2000;
// "studioacme.com.br/catalogo" vale como link: quem cola sem o https:// não vê erro. null quando não é um endereço.
export const enderecoDoLink = texto => {
  const limpo = texto.trim();
  if (!limpo || limpo.includes(' ')) return null;
  try {
    const url = new URL(limpo.includes('://') ? limpo : `https://${limpo}`);
    const site = ['http:', 'https:'].includes(url.protocol);
    const cabe = url.href.length <= LINK_LIMIT;
    return site && cabe && url.hostname.includes('.') ? url.href : null;
  } catch {
    return null;
  }
};

// A mensagem já leva o link escrito nela, e não só num botão: é a pessoa que o digitou, do jeito que se escreve um endereço.
const COMECOS_DE_LINK = ['https://', 'http://', 'www.'];
export const temLinkNoTexto = texto =>
  texto
    .toLowerCase()
    .split('\n')
    .flatMap(linha => linha.split(' '))
    .some(pedaco => COMECOS_DE_LINK.some(comeco => pedaco.startsWith(comeco)));

// A mensagem do Painel vai só com o texto: sem arquivo, sem botão e sem link escrito nela. No "só para quem me segue", é a que vem depois do
// convite.
export const vaiSemMaterial = painel =>
  !painel.file && !painel.button && !temLinkNoTexto(painel.message || '');

// O arquivo do dono pode ser de qualquer tipo. Foto, vídeo e áudio a Meta mostra dentro da conversa, até um
// tamanho; PDF, os outros (Word, Excel, zip) e os maiores a pessoa abre por um botão (#3480: o anexo de PDF abre atrás
// do aviso "link fora do Facebook"). O primeiro privado de um comentário é
// uma mensagem só: ali o arquivo vai sempre no botão (`direto`).
export const ARQUIVO_LIMIT_MB = 40;
const MB = 1024 * 1024;
const NA_CONVERSA = {
  image: { ate: 8 * MB, tipos: ['image/png', 'image/jpeg'] },
  video: {
    ate: 25 * MB,
    tipos: ['video/mp4', 'video/ogg', 'video/quicktime', 'video/webm'],
  },
  audio: {
    ate: 25 * MB,
    tipos: ['audio/aac', 'audio/mp4', 'audio/x-m4a', 'audio/wav'],
  },
};
export const arquivoGrande = arquivo => arquivo.size > ARQUIVO_LIMIT_MB * MB;
export const comoOArquivoChega = (arquivo, direto) => {
  if (direto) return 'button';
  const achado = Object.entries(NA_CONVERSA).find(
    ([, { ate, tipos }]) => tipos.includes(arquivo.type) && arquivo.size <= ate
  );
  return achado ? achado[0] : 'button';
};
