<script setup>
// #3793 PR 7 (r1) — renovar a chave da empresa no Google ou na Microsoft, sem entrar de novo: é o mesmo app, só a chave
// secreta muda. Chega aqui pelo cartão da tela do canal, quando o provedor recusou a chave (a caixa parou) ou quando a
// chave da Microsoft vence logo. Ao salvar, o servidor religa as caixas paradas pela chave (AccountEmailOauthApp), e a
// próxima leitura traz tudo o que chegou. O passo é no computador: no celular, o link vem para o e-mail da pessoa.
// O app apagado não se renova: a saída é criar a chave do zero, pela jornada de conectar o e-mail.
import { computed, onMounted, ref } from 'vue';
import { I18nT, useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { addMonths, format } from 'date-fns';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import EmailOauthAppAPI from 'dashboard/api/channel/emailOauthApp';
import Input from 'dashboard/components-next/input/Input.vue';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import MolduraDaJornada from '../MolduraDaJornada.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import PassoDoGuia from './PassoDoGuia.vue';
import AjudaDoEmail from './AjudaDoEmail.vue';
import { provedorDoEmail } from '../../../canal/avisoDoEmail';
import {
  MESES_DO_SEGREDO,
  descobertaPelaEscolha,
  guardarEmail,
  linkDaChaveDoGoogle,
  linkDaMicrosoft,
  pareceGuid,
} from './emailDaJornada';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();

const inboxId = computed(() => Number(route.params.inboxId));
const caixas = useMapGetter('inboxes/getInboxes');
const caixa = computed(
  () => (caixas.value || []).find(({ id }) => id === inboxId.value) || null
);
const provedor = computed(() =>
  caixa.value ? provedorDoEmail(caixa.value) : ''
);
const microsoft = computed(() => provedor.value === 'MICROSOFT');
const email = computed(() => caixa.value?.email || '');
// A caixa estava parada pela chave quando a pessoa chegou: o "pronto" diz que os e-mails voltam.
const estavaParada = ref(false);

const destinoDoCanal = computed(() => ({
  name: 'settings_inbox_show',
  params: { accountId: route.params.accountId, inboxId: inboxId.value },
}));
// No celular, o link que vai para o e-mail da pessoa abre esta mesma página no computador.
const estaPagina = computed(() => ({
  name: route.name,
  params: { accountId: route.params.accountId, inboxId: inboxId.value },
}));
// A caixa não existe mais (link antigo, caixa apagada): a pessoa vai direto à lista de canais, onde estão as caixas.
// A lista diz numa linha que o canal não existe mais.
const destinoDaLista = computed(() => ({
  name: 'settings_inbox_list',
  params: { accountId: route.params.accountId },
  query: { aviso: 'canal-sumiu' },
}));
const voltar = computed(() => ({
  para: destinoDoCanal.value,
  rotulo: caixa.value?.name || t('CANAIS_DE_ATENDIMENTO.TITULO'),
}));
// A chave da conta: o ID do app leva o botão direto à parte certa do console. A chave da plataforma (a da instalação,
// sem chave da conta) não se renova por aqui: quem renova é a nossa equipe.
const chave = ref({ estado: 'buscando' });
// Sem a caixa (a lista não carregou), o título não chuta o provedor.
// Sem a chave na conta, o caminho é criar uma do zero: o título diz isso.
const titulo = computed(() => {
  if (!provedor.value) return t('CONECTAR_EMAIL.RENOVAR.TITULO_NEUTRO');
  if (chave.value.estado === 'sem_chave')
    return microsoft.value
      ? t('CONECTAR_EMAIL.RENOVAR.SEM_CHAVE.TITULO_CRIAR_MICROSOFT')
      : t('CONECTAR_EMAIL.RENOVAR.SEM_CHAVE.TITULO_CRIAR_GOOGLE');
  return microsoft.value
    ? t('CONECTAR_EMAIL.RENOVAR.TITULO_MICROSOFT')
    : t('CONECTAR_EMAIL.RENOVAR.TITULO_GOOGLE');
});

// Da segunda falha em diante, a página traz o pedido de ajuda.
const falhasDaChave = ref(0);
const estadoDaChave = data => {
  if (!data.configured) return { estado: 'sem_chave' };
  if (data.source !== 'account') return { estado: 'da_plataforma' };
  return { estado: 'pronta', clientId: data.client_id || '' };
};
const buscarChave = async () => {
  chave.value = { estado: 'buscando' };
  try {
    const { data } = await EmailOauthAppAPI.get(provedor.value.toLowerCase());
    chave.value = estadoDaChave(data);
  } catch {
    falhasDaChave.value += 1;
    chave.value = { estado: 'falhou' };
  }
};

// Abrir a página (e o "Tentar de novo"): a caixa vem da lista já carregada ou da busca. A busca que falhou não diz que
// a caixa sumiu: a página avisa que não abriu e deixa tentar de novo.
const abrir = async () => {
  chave.value = { estado: 'buscando' };
  if (!caixa.value) {
    const buscou = await store.dispatch('inboxes/get');
    if (!buscou) {
      falhasDaChave.value += 1;
      chave.value = { estado: 'falhou' };
      return;
    }
    if (!caixa.value) {
      router.replace(destinoDaLista.value);
      return;
    }
  }
  // Caixa de senha não tem chave: a tela do canal já mostra o passo dela.
  if (!provedor.value) {
    router.replace(destinoDoCanal.value);
    return;
  }
  estavaParada.value = caixa.value.email_motivo_da_queda === 'chave_recusada';
  buscarChave();
};

onMounted(abrir);

const itens = computed(() => {
  const clientId = chave.value.clientId || '';
  if (microsoft.value)
    return [
      {
        texto: t('CONECTAR_EMAIL.RENOVAR.MICROSOFT.A'),
        link: {
          href: linkDaMicrosoft(
            'segredos',
            pareceGuid(clientId) ? clientId : ''
          ),
          rotulo: t('CONECTAR_EMAIL.RENOVAR.MICROSOFT.ABRIR'),
        },
      },
      { texto: t('CONECTAR_EMAIL.RENOVAR.MICROSOFT.B') },
      { texto: t('CONECTAR_EMAIL.RENOVAR.MICROSOFT.C') },
    ];
  return [
    {
      texto: t('CONECTAR_EMAIL.RENOVAR.GOOGLE.A'),
      link: {
        href: linkDaChaveDoGoogle(clientId),
        rotulo: t('CONECTAR_EMAIL.RENOVAR.GOOGLE.ABRIR'),
      },
    },
    { texto: t('CONECTAR_EMAIL.RENOVAR.GOOGLE.B') },
    { texto: t('CONECTAR_EMAIL.RENOVAR.GOOGLE.C') },
  ];
});

// O prazo vem no mais longo, como o passo manda escolher (Microsoft): só quem escolheu outro abre a escolha.
const meses = ref(String(MESES_DO_SEGREDO[0]));
const mudarPrazo = ref(false);
const opcoesDePrazo = computed(() =>
  MESES_DO_SEGREDO.map(n => ({
    value: String(n),
    label: t('INBOX_MGMT.OAUTH_CREDENTIALS.SECRET_EXPIRY_MONTHS', { meses: n }),
  }))
);
const prazoEscolhido = computed(
  () => opcoesDePrazo.value.find(opcao => opcao.value === meses.value)?.label
);

const segredo = ref('');
const tentou = ref(false);
const falta = computed(() => tentou.value && !segredo.value.trim());
// Na Microsoft, a coluna ao lado do Valor é a ID do segredo, e as duas parecem.
// No Google, o ID do app termina em .apps.googleusercontent.com.
const pareceId = computed(() => {
  const valor = segredo.value.trim();
  if (!valor) return false;
  return microsoft.value
    ? pareceGuid(valor)
    : valor.endsWith('.apps.googleusercontent.com');
});
// A chave nova do Google começa com GOCSPX-: o que não começa assim foi copiado errado (um pedaço, outra coisa).
const formatoErrado = computed(() => {
  const valor = segredo.value.trim();
  return (
    !microsoft.value &&
    !!valor &&
    !pareceId.value &&
    !valor.startsWith('GOCSPX-')
  );
});
const erroDoCampo = computed(() => {
  if (pareceId.value)
    return microsoft.value
      ? t('CONECTAR_EMAIL.M3.PARECE_ID')
      : t('CONECTAR_EMAIL.RENOVAR.GOOGLE.PARECE_ID');
  if (tentou.value && formatoErrado.value)
    return t('CONECTAR_EMAIL.RENOVAR.GOOGLE.FORMATO');
  if (falta.value) return t('CONECTAR_EMAIL.RENOVAR.FALTA');
  return '';
});
const salvando = ref(false);
const naoSalvou = ref(false);
const salva = ref(false);
const salvar = async () => {
  tentou.value = true;
  if (salvando.value || erroDoCampo.value) return;
  salvando.value = true;
  naoSalvou.value = false;
  try {
    await EmailOauthAppAPI.update(provedor.value.toLowerCase(), {
      clientSecret: segredo.value.trim(),
      ...(microsoft.value
        ? {
            segredoVenceEm: format(
              addMonths(new Date(), Number(meses.value)),
              'yyyy-MM-dd'
            ),
            segredoVenceEstimado: false,
          }
        : {}),
    });
    salva.value = true;
    segredo.value = '';
    // A tela do canal já abre sem o cartão da chave.
    store.dispatch('inboxes/get');
  } catch {
    naoSalvou.value = true;
  } finally {
    salvando.value = false;
  }
};

const textoDoPronto = computed(() => {
  const valores = {
    email: email.value,
    oProvedor: microsoft.value
      ? t('CANAIS_DE_ATENDIMENTO.CANAL.AVISO.EMAIL.PROVEDOR.MICROSOFT.O')
      : t('CANAIS_DE_ATENDIMENTO.CANAL.AVISO.EMAIL.PROVEDOR.GOOGLE.O'),
  };
  return estavaParada.value
    ? t('CONECTAR_EMAIL.RENOVAR.PRONTO.VOLTAM', valores)
    : t('CONECTAR_EMAIL.RENOVAR.PRONTO.CONTINUA', valores);
});

// O app foi apagado: a chave começa do zero, pela jornada, já com este e-mail.
const doZero = () => {
  guardarEmail({
    email: email.value,
    descoberta: descobertaPelaEscolha(
      microsoft.value ? 'outlook' : 'gmail',
      email.value
    ),
    conta: route.params.accountId,
  });
  router.push({
    name: 'settings_inboxes_page_channel',
    params: { accountId: route.params.accountId, sub_page: 'email' },
    query: { passo: microsoft.value ? 'm0' : 'g0' },
  });
};
</script>

<template>
  <MolduraDaJornada
    :passo="1"
    sem-trilho
    email
    :caixa-do-logo="caixa"
    :titulo="titulo"
    :voltar="voltar"
  >
    <section
      v-if="salva"
      data-chave-salva
      class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
    >
      <AvisoDaJornada
        tom="verde"
        icone="i-lucide-check"
        :titulo="$t('CONECTAR_EMAIL.RENOVAR.PRONTO.TITULO')"
        :texto="textoDoPronto"
      />
      <div class="flex flex-col sm:flex-row">
        <BotaoDaJornada
          data-voltar-ao-canal
          seta
          :para="destinoDoCanal"
          :rotulo="$t('CONECTAR_EMAIL.RENOVAR.PRONTO.VOLTAR')"
        />
      </div>
    </section>

    <AvisoDaJornada
      v-else-if="chave.estado === 'falhou'"
      data-chave-nao-abriu
      alerta
      tom="rubi"
      icone="i-lucide-wifi-off"
      :titulo="$t('CONECTAR_EMAIL.RENOVAR.NAO_ABRIU.TITULO')"
      :texto="$t('CONECTAR_EMAIL.RENOVAR.NAO_ABRIU.TEXTO')"
    >
      <template #acoes>
        <BotaoDaJornada
          data-tentar-de-novo
          :rotulo="$t('CONECTAR_EMAIL.RENOVAR.NAO_ABRIU.BOTAO')"
          @click="abrir"
        />
        <AjudaDoEmail
          v-if="falhasDaChave > 1"
          motivo="CHAVE"
          :rotulo="$t('CONECTAR_EMAIL.RENOVAR.NAO_ABRIU.AJUDA')"
          :email="email"
          :passo="titulo"
        />
      </template>
    </AvisoDaJornada>

    <AvisoDaJornada
      v-else-if="chave.estado === 'da_plataforma'"
      data-chave-da-plataforma
      tom="azul"
      icone="i-lucide-headset"
      :titulo="$t('CONECTAR_EMAIL.RENOVAR.DA_PLATAFORMA.TITULO')"
      :texto="
        $t('CONECTAR_EMAIL.RENOVAR.DA_PLATAFORMA.TEXTO', { email: email })
      "
    >
      <template #acoes>
        <AjudaDoEmail
          principal
          motivo="CHAVE_DA_PLATAFORMA"
          :rotulo="$t('CONECTAR_EMAIL.RENOVAR.DA_PLATAFORMA.BOTAO')"
          :email="email"
          :passo="titulo"
        />
      </template>
    </AvisoDaJornada>

    <AvisoDaJornada
      v-else-if="chave.estado === 'sem_chave'"
      data-sem-chave
      tom="azul"
      icone="i-lucide-key-round"
      :titulo="
        microsoft
          ? $t('CONECTAR_EMAIL.RENOVAR.SEM_CHAVE.TITULO_MICROSOFT')
          : $t('CONECTAR_EMAIL.RENOVAR.SEM_CHAVE.TITULO_GOOGLE')
      "
      :texto="$t('CONECTAR_EMAIL.RENOVAR.SEM_CHAVE.TEXTO', { email: email })"
    >
      <template #acoes>
        <BotaoDaJornada
          data-do-zero
          seta
          :rotulo="$t('CONECTAR_EMAIL.RENOVAR.DO_ZERO.LINK')"
          @click="doZero"
        />
      </template>
    </AvisoDaJornada>

    <PassoDoGuia
      v-else-if="caixa && provedor"
      :titulo="
        microsoft
          ? $t('CONECTAR_EMAIL.RENOVAR.PASSO_MICROSOFT')
          : $t('CONECTAR_EMAIL.RENOVAR.PASSO_GOOGLE')
      "
      :texto="$t('CONECTAR_EMAIL.RENOVAR.TEXTO')"
      :itens="chave.estado === 'pronta' ? itens : []"
      :email="email"
      :link="estaPagina"
      motivo-da-ajuda="CHAVE"
    >
      <form
        novalidate
        class="flex flex-col gap-4"
        data-colar-segredo
        @submit.prevent="salvar"
      >
        <Input
          v-model="segredo"
          data-campo="segredo"
          type="text"
          autocomplete="off"
          spellcheck="false"
          custom-input-class="!h-12 !text-base font-mono"
          wrap-message
          class="[&>p]:!text-sm [&>p.text-n-ruby-9]:!text-n-ruby-11"
          :label="
            microsoft
              ? $t('CONECTAR_EMAIL.RENOVAR.MICROSOFT.CAMPO')
              : $t('CONECTAR_EMAIL.RENOVAR.GOOGLE.CAMPO')
          "
          :message="
            erroDoCampo ||
            (microsoft ? $t('CONECTAR_EMAIL.RENOVAR.MICROSOFT.DICA') : '')
          "
          :message-type="erroDoCampo ? 'error' : 'info'"
        />
        <template v-if="microsoft">
          <p
            v-if="!mudarPrazo"
            data-prazo-escolhido
            class="flex flex-wrap items-center m-0 text-base gap-x-2 text-n-slate-11"
          >
            <I18nT
              keypath="CONECTAR_EMAIL.RENOVAR.MICROSOFT.PRAZO_ESCOLHIDO"
              tag="span"
            >
              <template #prazo>
                <span class="whitespace-nowrap">{{ prazoEscolhido }}</span>
              </template>
            </I18nT>
            <button
              type="button"
              data-mudar-prazo
              class="px-1 -mx-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
              @click="mudarPrazo = true"
            >
              {{ $t('CONECTAR_EMAIL.M3.MUDAR') }}
            </button>
          </p>
          <div v-else class="flex flex-col gap-1.5">
            <p
              id="renovar-chave-prazo"
              class="m-0 text-sm font-medium text-n-slate-12"
            >
              {{ $t('CONECTAR_EMAIL.M3.PRAZO') }}
            </p>
            <ChoiceSelect
              v-model="meses"
              trigger-id="renovar-chave-prazo-do-segredo"
              :aria-label="$t('CONECTAR_EMAIL.M3.PRAZO')"
              :options="opcoesDePrazo"
            />
          </div>
        </template>
        <AvisoDaJornada
          v-if="naoSalvou"
          alerta
          tom="rubi"
          :titulo="$t('CONECTAR_EMAIL.GUIA.SALVAR_ERRO.TITULO')"
          :texto="$t('CONECTAR_EMAIL.GUIA.SALVAR_ERRO.TEXTO')"
        />
        <div class="flex flex-col sm:flex-row">
          <BotaoDaJornada
            data-salvar-chave
            tipo="submit"
            seta
            :carregando="salvando"
            :rotulo="$t('CONECTAR_EMAIL.RENOVAR.SALVAR')"
          />
        </div>
      </form>
      <template #rodape>
        <p
          class="flex flex-wrap items-center m-0 text-base gap-x-2 text-n-slate-11"
        >
          {{ $t('CONECTAR_EMAIL.RENOVAR.DO_ZERO.PERGUNTA') }}
          <button
            type="button"
            data-do-zero
            class="px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="doZero"
          >
            {{ $t('CONECTAR_EMAIL.RENOVAR.DO_ZERO.LINK') }}
          </button>
        </p>
      </template>
    </PassoDoGuia>
  </MolduraDaJornada>
</template>
