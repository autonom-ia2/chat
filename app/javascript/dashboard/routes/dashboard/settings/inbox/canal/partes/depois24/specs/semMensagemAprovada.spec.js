import ptBR from 'dashboard/i18n/locale/pt_BR/canalDepoisDe24h.json';
import en from 'dashboard/i18n/locale/en/canalDepoisDe24h.json';

// #3831: quem usa a tela não fala "mensagem aprovada". A parte Depois de 24 horas diz que a mensagem é paga e passa
// pelo WhatsApp ("as mensagens prontas que o WhatsApp cobra").
const textos = objeto =>
  Object.values(objeto).flatMap(valor =>
    typeof valor === 'string' ? [valor] : textos(valor)
  );

describe('Depois de 24 horas sem "mensagem aprovada"', () => {
  it('nenhum texto em pt_BR diz "aprovada" nem "aprovado"', () => {
    const comTermo = textos(ptBR).filter(texto =>
      ['aprovada', 'aprovado'].some(termo =>
        texto.toLowerCase().includes(termo)
      )
    );
    expect(comTermo).toEqual([]);
  });

  it('nenhum texto em en diz "approved"', () => {
    const comTermo = textos(en).filter(texto =>
      texto.toLowerCase().includes('approved')
    );
    expect(comTermo).toEqual([]);
  });
});
