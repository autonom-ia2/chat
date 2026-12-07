// O que um toque no documento faz (#3466), como no WhatsApp Web: o que o navegador
// mostra com segurança abre dentro do painel; o resto baixa, como antes.
//
// Decide pelo `content_type` que o servidor identificou pelo conteúdo do arquivo (não
// pela extensão do nome). Só abre o que é do nosso Active Storage: link de fora pode
// ser qualquer página. HTML, SVG e afins nunca entram aqui: abrir isso dentro do
// painel seria rodar código de terceiro (o Rails já os entrega só como download).
import { doActiveStorage } from './enderecoParaBaixar';

const PDF = 'application/pdf';
const IMAGENS = ['image/png', 'image/jpeg', 'image/webp', 'image/gif'];

// No celular (tela de toque), o documento abre no visualizador do próprio aparelho,
// noutra aba, sem salvar: lá a pinça amplia. O quadro de PDF embutido não é confiável
// no celular (o Chrome do Android não mostra; o iPhone mostra pela metade), e a galeria
// do painel não cabe numa tela estreita. Navegador de computador sem visualizador de
// PDF também manda o PDF para a aba.
const ambiente = () => ({
  toque: Boolean(globalThis.matchMedia?.('(pointer: coarse)').matches),
  visualizadorDePdf: globalThis.navigator?.pdfViewerEnabled !== false,
});

// 'pdf': visualizador do painel. 'imagem': galeria do painel (zoom, girar). 'aba':
// visualizador do aparelho. 'baixar': todo o resto.
export const comoAbrirDocumento = (
  anexo = {},
  { toque, visualizadorDePdf } = ambiente()
) => {
  if (!doActiveStorage(anexo.dataUrl)) return 'baixar';
  const tipo = String(anexo.contentType || '').toLowerCase();
  if (tipo === PDF) return toque || !visualizadorDePdf ? 'aba' : 'pdf';
  if (IMAGENS.includes(tipo)) return toque ? 'aba' : 'imagem';
  return 'baixar';
};
