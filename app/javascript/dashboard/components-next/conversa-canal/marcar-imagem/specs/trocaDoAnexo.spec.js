import { TEMPO_MAXIMO, concluirTroca, trocarAnexo } from '../trocaDoAnexo';

const MARCADA = new File(['marcada'], 'image.png', { type: 'image/png' });

describe('trocaDoAnexo', () => {
  const comecar = (anexo = { thumb: 'original' }) => {
    const enviar = vi.fn();
    const promessa = trocarAnexo({ anexo, arquivo: MARCADA, enviar });
    return { anexo, promessa, enviado: enviar.mock.calls[0][0] };
  };
  const novoDe = enviado => ({ resource: enviado, thumb: 'marcada' });

  beforeEach(() => vi.useFakeTimers());
  afterEach(() => vi.useRealTimers());

  it('manda a imagem marcada pelo caminho de sempre, como documento se era', () => {
    const { enviado } = comecar({ comoDocumento: true });
    expect(enviado).toMatchObject({
      name: 'image.png',
      type: 'image/png',
      size: MARCADA.size,
      comoDocumento: true,
    });
    expect(enviado.file).toBe(MARCADA);
  });

  it('põe a marcada no lugar da original, sem segurar a original na memória', async () => {
    const { anexo, promessa, enviado } = comecar();
    const antes = { thumb: 'antes' };
    const depois = { thumb: 'depois' };
    const lista = [antes, anexo, depois];
    concluirTroca(lista, novoDe(enviado), enviado.troca);
    await promessa;
    expect(lista.map(({ thumb }) => thumb)).toEqual([
      'antes',
      'marcada',
      'depois',
    ]);
    expect(lista[1].marcada).toBe(true);
    expect(lista[1].resource.file).toBe(MARCADA);
    expect(lista[1].resource.troca).toBeUndefined();
  });

  it('falha, e nada entra, quando o anexo já saiu da lista', async () => {
    const { promessa, enviado } = comecar();
    const lista = [{ thumb: 'outro' }];
    concluirTroca(lista, novoDe(enviado), enviado.troca);
    await expect(promessa).rejects.toBeUndefined();
    expect(lista).toEqual([{ thumb: 'outro' }]);
  });

  it('passado o tempo, falha; o que chegar depois não mexe no anexo', async () => {
    const { anexo, promessa, enviado } = comecar();
    const falhou = expect(promessa).rejects.toBeUndefined();
    vi.advanceTimersByTime(TEMPO_MAXIMO);
    await falhou;
    const lista = [anexo];
    concluirTroca(lista, novoDe(enviado), enviado.troca);
    expect(lista).toEqual([{ thumb: 'original' }]);
  });
});
