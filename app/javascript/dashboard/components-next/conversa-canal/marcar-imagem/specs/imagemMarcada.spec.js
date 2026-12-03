import { CORES, FERRAMENTAS, comecarMarca, continuarMarca } from '../marcas';
import {
  GrandeDemaisParaOAparelho,
  QUALIDADE_MENOR,
  cabeNoAparelho,
  gerarImagemMarcada,
  podeMarcar,
} from '../imagemMarcada';

describe('imagemMarcada', () => {
  it('só PNG e JPEG ganham o Marcar', () => {
    expect(['image/png', 'image/jpeg'].every(podeMarcar)).toBe(true);
    expect(
      [
        'image/gif',
        'image/webp',
        'image/heic',
        'image/svg+xml',
        'application/pdf',
        '',
        undefined,
      ].some(podeMarcar)
    ).toBe(false);
  });

  it('sabe quando a imagem não cabe no aparelho: o ponto pintado não fica', () => {
    const comPonto = opacidade => ({
      fillRect: vi.fn(),
      getImageData: () => ({ data: [0, 0, 0, opacidade] }),
    });
    const criar = vi.spyOn(document, 'createElement');
    const foto = { naturalWidth: 6000, naturalHeight: 4000 };
    const cabe = contexto => {
      criar.mockReturnValue({ getContext: () => contexto });
      return cabeNoAparelho(foto);
    };
    expect(cabe(comPonto(255))).toBe(true);
    expect(cabe(comPonto(0))).toBe(false);
    expect(cabe(null)).toBe(false);
    criar.mockRestore();
  });

  describe('gerarImagemMarcada', () => {
    const foto = { naturalWidth: 1600, naturalHeight: 1000 };
    let tela;
    let conteudo;
    let desenhos;

    beforeEach(() => {
      conteudo = new Blob(['x']);
      desenhos = [];
      tela = {
        getContext: () =>
          new Proxy(
            {},
            {
              get:
                (alvo, nome) =>
                (...valores) =>
                  desenhos.push([nome, ...valores]),
              set: () => true,
            }
          ),
        toBlob: vi.fn((pronto, tipo) => pronto(conteudo, tipo)),
      };
      vi.spyOn(document, 'createElement').mockReturnValue(tela);
    });
    afterEach(() => vi.restoreAllMocks());

    it('mantém largura, altura, nome e tipo da original', async () => {
      const arquivo = await gerarImagemMarcada({
        foto,
        marcas: [],
        nome: 'foto.jpg',
        tipo: 'image/jpeg',
      });
      expect([tela.width, tela.height]).toEqual([1600, 1000]);
      expect([arquivo.name, arquivo.type]).toEqual(['foto.jpg', 'image/jpeg']);
      expect(tela.toBlob.mock.calls[0][1]).toBe('image/jpeg');
    });

    it('usa a qualidade pedida; sem pedido, a mais alta', async () => {
      const pedido = { foto, marcas: [], nome: 'foto.jpg', tipo: 'image/jpeg' };
      await gerarImagemMarcada(pedido);
      await gerarImagemMarcada({ ...pedido, qualidade: QUALIDADE_MENOR });
      expect(tela.toBlob.mock.calls.map(([, , valor]) => valor)).toEqual([
        0.92,
        QUALIDADE_MENOR,
      ]);
    });

    it('desenha a foto inteira e, por cima, as marcas', async () => {
      const marca = continuarMarca(
        comecarMarca({
          tipo: FERRAMENTAS.SETA,
          cor: CORES[0],
          ponto: { x: 100, y: 100 },
        }),
        { x: 400, y: 300 }
      );
      await gerarImagemMarcada({
        foto,
        marcas: [marca],
        nome: 'image.png',
        tipo: 'image/png',
      });
      expect(desenhos[0]).toEqual(['drawImage', foto, 0, 0, 1600, 1000]);
      expect(desenhos.slice(1).map(([nome]) => nome)).toContain('stroke');
    });

    it('falha quando o navegador não gera o arquivo', async () => {
      conteudo = null;
      await expect(
        gerarImagemMarcada({
          foto,
          marcas: [],
          nome: 'image.png',
          tipo: 'image/png',
        })
      ).rejects.toBeInstanceOf(GrandeDemaisParaOAparelho);
    });
  });
});
