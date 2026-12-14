import ptBR from 'dashboard/i18n/locale/pt_BR/inboxMgmt.json';
import en from 'dashboard/i18n/locale/en/inboxMgmt.json';
import corretoraPtBR from 'dashboard/i18n/pacotes/seguros/corretora/pt_BR.json';
import saudePtBR from 'dashboard/i18n/pacotes/seguros/saude_beneficios/pt_BR.json';

// #3868: a tela antiga do celular que responde depois de 24 horas fala como a tela nova: "celular", "WhatsApp oficial" e
// "as mensagens prontas que o WhatsApp cobra". Nem "WhatsApp API", nem "mensagem aprovada", nem "lembrete do CRM".
const textos = objeto =>
  Object.values(objeto).flatMap(valor =>
    typeof valor === 'string' ? [valor] : textos(valor)
  );

const comAlgum = (lista, termos) =>
  lista.filter(texto =>
    termos.some(termo => texto.toLowerCase().includes(termo))
  );

const dasTelasDoCelular = ({ INBOX_MGMT: mgmt }) => [
  ...textos(mgmt.WHATSAPP_HYBRID),
  mgmt.TABS.WHATSAPP_API,
  mgmt.ADD.AUTH.CHANNEL.WHATSAPP_API.TITLE,
];

describe('celular depois de 24 horas, tela antiga, sem termo técnico', () => {
  it('pt_BR: nada de "WhatsApp API", "aprovada" ou "lembrete do CRM"', () => {
    const termos = [
      'whatsapp api',
      'aprovad',
      'lembrete do crm',
      'api oficial',
    ];
    expect(comAlgum(dasTelasDoCelular(ptBR), termos)).toEqual([]);
    expect(
      comAlgum(textos(corretoraPtBR.INBOX_MGMT.WHATSAPP_HYBRID), termos)
    ).toEqual([]);
    expect(
      comAlgum(textos(saudePtBR.INBOX_MGMT.WHATSAPP_HYBRID), termos)
    ).toEqual([]);
  });

  it('en: nada de "WhatsApp API", "approved" ou "CRM reminder"', () => {
    const termos = ['whatsapp api', 'approved', 'crm reminder', 'official api'];
    expect(comAlgum(dasTelasDoCelular(en), termos)).toEqual([]);
  });
});
