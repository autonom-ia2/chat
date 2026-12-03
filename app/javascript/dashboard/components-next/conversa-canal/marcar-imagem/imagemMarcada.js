// Que imagem ganha o "Marcar" e como sai o arquivo com as marcas (#3328).
import { desenharMarcas } from './marcas';

// PNG e JPEG são os formatos que todo canal trata como foto. GIF, WebP, HEIC e SVG
// seguem como antes, sem o botão.
const TIPOS_QUE_MARCAM = ['image/png', 'image/jpeg'];
const QUALIDADE_DO_JPEG = 0.92;
// Salva de novo, a foto cresce; com esta qualidade ela volta a caber no limite da caixa.
export const QUALIDADE_MENOR = 0.8;

// O Safari do iPhone não gera imagem acima de um tanto de pixels.
export class GrandeDemaisParaOAparelho extends Error {}

export const podeMarcar = tipo => TIPOS_QUE_MARCAM.includes(tipo);

// Acima do que o aparelho aguenta, a tela de desenho sai vazia: o ponto pintado não fica.
export const cabeNoAparelho = ({ naturalWidth, naturalHeight }) => {
  const tela = document.createElement('canvas');
  tela.width = naturalWidth;
  tela.height = naturalHeight;
  const contexto = tela.getContext('2d');
  if (!contexto) return false;
  contexto.fillRect(naturalWidth - 1, naturalHeight - 1, 1, 1);
  const [, , , pintou] = contexto.getImageData(
    naturalWidth - 1,
    naturalHeight - 1,
    1,
    1
  ).data;
  // Devolve a memória na hora, sem esperar o navegador.
  tela.width = 0;
  return pintou > 0;
};

// `foto`: o <img> já aberto (o navegador já pôs em pé a foto tirada de lado).
// O arquivo sai com a mesma largura e altura, o mesmo nome e o mesmo tipo da original.
export const gerarImagemMarcada = async ({
  foto,
  marcas,
  nome,
  tipo,
  qualidade = QUALIDADE_DO_JPEG,
}) => {
  const imagem = { largura: foto.naturalWidth, altura: foto.naturalHeight };
  const tela = document.createElement('canvas');
  tela.width = imagem.largura;
  tela.height = imagem.altura;
  const contexto = tela.getContext('2d');
  contexto.drawImage(foto, 0, 0, imagem.largura, imagem.altura);
  desenharMarcas(contexto, marcas, imagem);
  const conteudo = await new Promise(resolve => {
    tela.toBlob(resolve, tipo, qualidade);
  });
  if (!conteudo) throw new GrandeDemaisParaOAparelho();
  return new File([conteudo], nome, { type: tipo });
};
