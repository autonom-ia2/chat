import {
  GrandeDemaisParaOAparelho,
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

  describe('gerarImagemMarcada', () => {
    const foto = { naturalWidth: 1600, naturalHeight: 1000 };
    let tela;
    let conteudo;

    beforeEach(() => {
      conteudo = new Blob(['x']);
      tela = {
        getContext: () => ({ drawImage: vi.fn() }),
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
