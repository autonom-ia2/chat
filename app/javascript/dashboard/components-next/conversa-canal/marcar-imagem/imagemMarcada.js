// Que imagem ganha o "Marcar" e como sai o arquivo com as marcas (#3328).
import { desenharMarcas } from './marcas';

// PNG e JPEG são os formatos que todo canal trata como foto. GIF, WebP, HEIC e SVG
// seguem como antes, sem o botão.
const TIPOS_QUE_MARCAM = ['image/png', 'image/jpeg'];
const QUALIDADE_DO_JPEG = 0.92;

// O Safari do iPhone não gera imagem acima de um tanto de pixels.
export class GrandeDemaisParaOAparelho extends Error {}

export const podeMarcar = tipo => TIPOS_QUE_MARCAM.includes(tipo);

// `foto`: o <img> já aberto (o navegador já pôs em pé a foto tirada de lado).
// O arquivo sai com a mesma largura e altura, o mesmo nome e o mesmo tipo da original.
export const gerarImagemMarcada = async ({ foto, marcas, nome, tipo }) => {
  const imagem = { largura: foto.naturalWidth, altura: foto.naturalHeight };
  const tela = document.createElement('canvas');
  tela.width = imagem.largura;
  tela.height = imagem.altura;
  const contexto = tela.getContext('2d');
  contexto.drawImage(foto, 0, 0, imagem.largura, imagem.altura);
  desenharMarcas(contexto, marcas, imagem);
  const conteudo = await new Promise(resolve => {
    tela.toBlob(resolve, tipo, QUALIDADE_DO_JPEG);
  });
  if (!conteudo) throw new GrandeDemaisParaOAparelho();
  return new File([conteudo], nome, { type: tipo });
};
