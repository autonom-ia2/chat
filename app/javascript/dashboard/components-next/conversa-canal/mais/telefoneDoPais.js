// Telefone do contato no "+" (#1702): o atendente escolhe o país (Brasil por
// padrão) e digita o número como fala, que já sai formatado do jeito daquele
// país. O sistema não adivinha o país: ele vem da escolha. Mesmo modelo do
// PhoneCountryInput do Orth (google-saas), com a libphonenumber-js.
import {
  AsYouType,
  getCountries,
  getCountryCallingCode,
  getExampleNumber,
  parsePhoneNumberFromString,
} from 'libphonenumber-js';
import exemplos from 'libphonenumber-js/examples.mobile.json';

export const PAIS_PADRAO = 'BR';

// "BR" → 🇧🇷: cada letra vira o seu indicador regional.
const bandeira = sigla =>
  [...sigla.toUpperCase()]
    .map(letra => String.fromCodePoint(127397 + letra.charCodeAt(0)))
    .join('');

const nomesPorIdioma = new Map();

// Um por país, em ordem alfabética no idioma do painel. O botão mostra só
// bandeira e DDI; a lista mostra também o nome, e digitar o nome pula para ele.
export const paisesDoTelefone = idioma => {
  if (nomesPorIdioma.has(idioma)) return nomesPorIdioma.get(idioma);
  const nomes = new Intl.DisplayNames([idioma], { type: 'region' });
  const paises = getCountries()
    .map(sigla => {
      const nome = nomes.of(sigla) || sigla;
      const ddi = `+${getCountryCallingCode(sigla)}`;
      return {
        value: sigla,
        label: `${bandeira(sigla)} ${nome} (${ddi})`,
        shortLabel: `${bandeira(sigla)} ${ddi}`,
        searchLabel: nome,
      };
    })
    .sort((a, b) => a.searchLabel.localeCompare(b.searchLabel, idioma));
  nomesPorIdioma.set(idioma, paises);
  return paises;
};

export const soDigitosDoTelefone = texto =>
  [...String(texto || '')].filter(c => c >= '0' && c <= '9').join('');

// O número como o país escreve, enquanto digita: "11987654321" → "(11) 98765-4321".
export const formatarNoPais = (digitos, pais) =>
  digitos ? new AsYouType(pais).input(digitos) : '';

// Exemplo do país, para o campo vazio: "(11) 96123-4567" no Brasil.
export const exemploDoPais = pais =>
  getExampleNumber(pais, exemplos)?.formatNational() || '';

// O número completo (+5511987654321), só quando é um número válido daquele país.
export const telefoneCompleto = (digitos, pais) => {
  const numero = parsePhoneNumberFromString(digitos || '', pais);
  return numero?.isValid() ? numero.number : '';
};

// O número como a pessoa escreveu, com o código do país na frente ("1198" no
// Brasil → "+551198"), mesmo sem ser um número válido: para a tela em que quem
// confere o número é o servidor (#2896).
export const telefoneComoEscrito = (digitos, pais) =>
  digitos ? `+${getCountryCallingCode(pais)}${digitos}` : '';

// Número com + (contato da base, colado ou digitado): separa país e número
// assim que o código do país fica claro ("+55" já é Brasil). Enquanto não fica
// (só "+", "+1" de vários países, "+800" sem país), devolve o texto como está
// em `cru`: o campo mostra o que a pessoa escreveu e não vale como número.
// Sem + não adivinha: fica no país escolhido.
export const separarTelefone = (texto, paisAtual = PAIS_PADRAO) => {
  const bruto = String(texto || '').trim();
  if (!bruto.startsWith('+')) {
    return { pais: paisAtual, digitos: soDigitosDoTelefone(bruto), cru: '' };
  }
  const leitor = new AsYouType();
  leitor.input(bruto);
  const pais = leitor.getCountry();
  if (!pais) return { pais: paisAtual, digitos: '', cru: bruto };
  return { pais, digitos: leitor.getNationalNumber(), cru: '' };
};

// Onde fica o cursor depois de formatar: logo depois do mesmo número de
// dígitos que estavam antes dele.
export const posicaoDepoisDosDigitos = (formatado, quantos) => {
  if (quantos <= 0) return 0;
  let vistos = 0;
  for (let i = 0; i < formatado.length; i += 1) {
    if (formatado[i] >= '0' && formatado[i] <= '9') vistos += 1;
    if (vistos === quantos) return i + 1;
  }
  return formatado.length;
};

const semParenteses = texto =>
  [...texto].filter(letra => letra !== '(' && letra !== ')').join('');

// Telefone gravado (+5541966665555) do jeito que se lê: "+55 41 96666-5555".
// O formato internacional da biblioteca tira o hífen do número do Brasil
// ("+55 41 96666 5555"); no Brasil vale o DDI com o formato nacional. Os outros
// países ficam no internacional. O que não é número possível (com DDI) volta como veio.
// Usado pela lista de conversas (#2202).
export const telefoneLegivel = texto => {
  const numero = parsePhoneNumberFromString(String(texto || '').trim());
  if (!numero?.isPossible()) return texto || '';
  if (numero.country !== PAIS_PADRAO) return numero.formatInternational();
  return `+${numero.countryCallingCode} ${semParenteses(numero.formatNational())}`;
};

// #3614: o WhatsApp guarda o celular antigo do Brasil sem o nono dígito (55 + DDD + 8 números), e a sessão do WhatsApp
// do celular nasce com esse número. Na tela vai o número que a pessoa conhece, com o 9. Celular do Brasil começa com 6 a
// 9 depois do DDD; fixo (2 a 5) fica como está.
const DDI_DO_BRASIL = '55';
const CELULAR_SEM_O_NONO = 12;
const INICIO_DE_CELULAR = '6789';
export const comNonoDigito = texto => {
  const digitos = soDigitosDoTelefone(texto);
  const semONono =
    digitos.length === CELULAR_SEM_O_NONO &&
    digitos.startsWith(DDI_DO_BRASIL) &&
    INICIO_DE_CELULAR.includes(digitos[4]);
  if (!semONono) return texto;
  return `+${digitos.slice(0, 4)}9${digitos.slice(4)}`;
};

// O nome é só um telefone ("+55 11 95555-4444", "5511955554444"): o avatar mostra o ícone de
// pessoa em vez das iniciais ("+5"), que não dizem nada (#2202).
const SINAIS_DO_TELEFONE = ' +()-.';
const MINIMO_DE_DIGITOS_NO_NOME = 8;
export const nomeEhTelefone = nome => {
  const texto = String(nome || '').trim();
  const digitos = soDigitosDoTelefone(texto);
  return (
    digitos.length >= MINIMO_DE_DIGITOS_NO_NOME &&
    [...texto].every(
      c => (c >= '0' && c <= '9') || SINAIS_DO_TELEFONE.includes(c)
    )
  );
};

// #3614: o telefone do canal com a bandeira do país e o número como o país escreve, sem o DDI:
// "+55 11 97654-3210" → { pais: 'BR', numero: '(11) 97654-3210' }. O celular antigo do Brasil ganha antes o nono
// dígito. O que não é telefone (nome, e-mail, site) ou não é número possível volta como veio, sem país.
export const telefoneComBandeira = texto => {
  const original = String(texto || '');
  const comoVeio = { pais: '', numero: original };
  if (!nomeEhTelefone(original)) return comoVeio;
  const numero = parsePhoneNumberFromString(comNonoDigito(original.trim()));
  if (!numero?.isPossible() || !numero.country) return comoVeio;
  return { pais: numero.country, numero: numero.formatNational() };
};

// #3651: o número num texto que a pessoa vai discar ("mande um oi para …"): do Brasil, como se escreve aqui, (11) 98765-4321;
// de fora, com o DDI, para dar para discar de um celular brasileiro.
export const telefoneNoTexto = texto => {
  const { pais, numero } = telefoneComBandeira(texto);
  return pais === PAIS_PADRAO ? numero : telefoneLegivel(texto);
};

// Nome que é só o número (contato criado pelo telefone, com ou sem "+") vira o telefone legível.
export const nomeOuTelefone = (nome, telefone) => {
  const mesmoNumero =
    nomeEhTelefone(nome) &&
    soDigitosDoTelefone(nome) === soDigitosDoTelefone(telefone);
  if (mesmoNumero) return telefoneLegivel(telefone);
  return nome || telefoneLegivel(telefone);
};

// O nome do contato para mostrar na tela (#2255), com o telefone em snake_case (servidor) ou camelCase (store).
// Só exibição: o nome gravado não muda.
export const nomeDoContatoNaTela = contato =>
  nomeOuTelefone(
    contato?.name || '',
    contato?.phone_number || contato?.phoneNumber || ''
  );
