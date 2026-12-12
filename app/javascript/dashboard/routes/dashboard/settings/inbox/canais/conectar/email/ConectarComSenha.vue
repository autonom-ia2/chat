<script setup>
// #3793 PR 5 — o e-mail que entra com senha (Locaweb, Hostinger, UOL, Zoho, o servidor do próprio site). A pessoa só
// digita a senha: os servidores vêm da descoberta e o servidor confere a entrada e a saída antes de criar o canal. Se
// um endereço não responde, tenta o próximo. O que deu errado vira um texto próprio: a senha recusada, o acesso por apps
// que falta ligar, o servidor que não respondeu, o envio recusado, o e-mail que já está em outra conta. Quem cuida da
// tecnologia vê e muda os servidores em "Para quem cuida da tecnologia".
import { computed, onBeforeUnmount, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useStore } from 'dashboard/composables/store';
import WebChannel from 'dashboard/api/channel/webChannel';
import Input from 'dashboard/components-next/input/Input.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import { ROTAS } from '../jornada';
import AjudaDoEmail from './AjudaDoEmail.vue';
import { useContextoDoEmail } from './contexto';
import {
  AJUDA_DA_KINGHOST,
  PAGINA_DA_SENHA_DE_APP,
  caixaComSenha,
  motivoQueExplica,
  ondeLigarOAcesso,
  resultadoDaDescoberta,
  servidoresParaTentar,
  tentaOProximo,
} from './emailDaJornada';

// O número de cada passo, só para os olhos (aria-hidden).
const NUMERO = [1, 2];
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const ctx = useContextoDoEmail();

const descoberta = computed(() => ctx.descoberta.value || {});
const resultado = computed(() => resultadoDaDescoberta(descoberta.value));
const nome = computed(() => descoberta.value.nome || '');
const avisos = computed(() => descoberta.value.avisos || []);

const cabecalho = computed(() => {
  const email = ctx.email.value;
  if (resultado.value === 'senha_de_app')
    return {
      titulo: t('CONECTAR_EMAIL.SENHA_DE_APP.TITULO', { nome: nome.value }),
      texto: t('CONECTAR_EMAIL.SENHA_DE_APP.TEXTO', { app: ctx.app.value }),
    };
  if (resultado.value === 'desconhecido')
    return {
      titulo: t('CONECTAR_EMAIL.SENHA.DESCONHECIDO.TITULO', { email }),
      texto: t('CONECTAR_EMAIL.SENHA.DESCONHECIDO.APOIO'),
    };
  if (resultado.value === 'indisponivel')
    return {
      titulo: t('CONECTAR_EMAIL.SENHA.INDISPONIVEL.TITULO'),
      texto: t('CONECTAR_EMAIL.SENHA.INDISPONIVEL.APOIO'),
    };
  if (nome.value)
    return {
      titulo: t('CONECTAR_EMAIL.SENHA.PROVEDOR', { nome: nome.value }),
      texto: t('CONECTAR_EMAIL.SENHA.PROVEDOR_TEXTO'),
    };
  return {
    titulo: t('CONECTAR_EMAIL.SENHA.SITE'),
    texto: t('CONECTAR_EMAIL.SENHA.SITE_TEXTO'),
  };
});
const paginaDaSenhaDeApp = computed(
  () => PAGINA_DA_SENHA_DE_APP[descoberta.value.provedor] || ''
);

const senha = ref('');
const mostrar = ref(false);
const faltaSenha = ref(false);

// Os servidores: os da descoberta (ou os mais comuns no domínio). O primeiro aparece para quem cuida da tecnologia
// mudar; mudou, só ele é tentado.
// A tela é montada de novo a cada e-mail (`key` no ResultadoDoEmail): a lista vale para este e-mail.
const tentativas = servidoresParaTentar(descoberta.value, ctx.email.value);
const primeiro = tentativas[0];
const tecnico = ref({
  entrada: primeiro?.entrada.endereco || '',
  portaDeEntrada: String(primeiro?.entrada.porta || 993),
  saida: primeiro?.saida.endereco || '',
  portaDeSaida: String(primeiro?.saida.porta || 465),
});
const abertoOTecnico = ref(false);
const mudouOTecnico = () =>
  !primeiro ||
  tecnico.value.entrada.trim() !== primeiro.entrada.endereco ||
  tecnico.value.saida.trim() !== primeiro.saida.endereco ||
  Number(tecnico.value.portaDeEntrada) !== Number(primeiro.entrada.porta) ||
  Number(tecnico.value.portaDeSaida) !== Number(primeiro.saida.porta);
const servidorDoTecnico = () => ({
  entrada: {
    endereco: tecnico.value.entrada.trim(),
    porta: Number(tecnico.value.portaDeEntrada),
    seguranca:
      Number(tecnico.value.portaDeEntrada) === 143 ? 'starttls' : 'ssl',
    login: primeiro?.entrada.login || 'email',
  },
  saida: {
    endereco: tecnico.value.saida.trim(),
    porta: Number(tecnico.value.portaDeSaida),
    seguranca: Number(tecnico.value.portaDeSaida) === 465 ? 'ssl' : 'starttls',
    login: primeiro?.saida.login || 'email',
  },
});

const conectando = ref(false);
// Saiu da tela (outro e-mail, outra busca) no meio das tentativas: as que faltam não seguem, e a resposta que chegar
// depois não leva a pessoa a lugar nenhum.
let naTela = true;
onBeforeUnmount(() => {
  naTela = false;
});
// O motivo do servidor (EmailConexao::FalhaNoTeste) que explica a falha, ou ''.
const motivo = ref('');
const conectar = async () => {
  if (conectando.value) return;
  faltaSenha.value = !senha.value;
  if (faltaSenha.value) return;
  conectando.value = true;
  motivo.value = '';
  const servidores = mudouOTecnico() ? [servidorDoTecnico()] : tentativas;
  const email = ctx.email.value;
  const codigos = [];
  /* eslint-disable no-await-in-loop, no-restricted-syntax -- um servidor por vez: o próximo só se o anterior não respondeu */
  for (const servidor of servidores) {
    try {
      const { data } = await WebChannel.create(
        caixaComSenha({ email, senha: senha.value, servidor })
      );
      store.commit('inboxes/ADD_INBOXES', data);
      if (!naTela) return;
      router.push({
        name: ROTAS.QUEM,
        params: { accountId: route.params.accountId, inbox_id: data.id },
      });
      return;
    } catch (error) {
      if (!naTela) return;
      const codigo = error?.response?.data?.codigo || 'entrada_falhou';
      codigos.push(codigo);
      if (!tentaOProximo(codigo)) break;
    }
  }
  /* eslint-enable no-await-in-loop, no-restricted-syntax */
  motivo.value = motivoQueExplica(codigos);
  if (
    ['servidor_recusado', 'entrada_servidor', 'saida_servidor'].includes(
      motivo.value
    )
  )
    // Na KingHost, a saída recusada é o SMTP internacional: o conserto está no aviso, não na parte técnica.
    abertoOTecnico.value = !(
      motivo.value.startsWith('saida') &&
      avisos.value.includes('smtp_internacional')
    );
  conectando.value = false;
};

// O texto de cada motivo.
const senhaRecusada = computed(() =>
  ['entrada_senha', 'saida_senha'].includes(motivo.value)
);
const kinghost = computed(
  () =>
    motivo.value.startsWith('saida') &&
    avisos.value.includes('smtp_internacional')
);
const ondeLigar = computed(() => {
  const qual = ondeLigarOAcesso(descoberta.value.provedor);
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return qual ? t(`CONECTAR_EMAIL.ERRO_SENHA.ONDE_LIGAR.${qual}`) : '';
});
const erroParaAjuda = computed(() => motivo.value);
const senhaDeApp = computed(() => resultado.value === 'senha_de_app');
const dicaDaSenha = computed(() => {
  if (senhaDeApp.value) return t('CONECTAR_EMAIL.SENHA_DE_APP.DICA');
  return nome.value
    ? t('CONECTAR_EMAIL.SENHA.DICA_PROVEDOR', { nome: nome.value })
    : t('CONECTAR_EMAIL.SENHA.DICA');
});
// O e-mail já é canal de outra conta: a senha não importa mais, então campo e parte técnica saem da tela.
const emOutraConta = computed(() => motivo.value === 'email_ja_conectado');
// Provedor conhecido que pede senha de app: os servidores já são conhecidos, a parte técnica só atrapalha.
const comTecnico = computed(
  () =>
    !emOutraConta.value &&
    (!senhaDeApp.value ||
      ['entrada_servidor', 'saida_servidor'].includes(motivo.value))
);
// A KingHost recusa o envio de fora do Brasil sem o SMTP internacional: o aviso vem antes da senha.
const avisoKinghost = computed(() =>
  avisos.value.includes('smtp_internacional')
);
</script>

<template>
  <div data-conectar-com-senha class="flex flex-col gap-5">
    <div class="flex items-start gap-4">
      <span
        class="grid shrink-0 place-items-center size-12 rounded-2xl bg-n-alpha-2"
        aria-hidden="true"
      >
        <span class="i-lucide-mail size-6 text-n-slate-12" />
      </span>
      <div class="flex flex-col min-w-0 gap-0.5">
        <p class="m-0 text-lg font-semibold text-n-slate-12 text-balance">
          {{ cabecalho.titulo }}
        </p>
        <p class="m-0 text-base leading-relaxed text-n-slate-11">
          {{ cabecalho.texto }}
        </p>
      </div>
    </div>

    <ol
      v-if="resultado === 'senha_de_app'"
      class="flex flex-col gap-3 p-0 m-0 list-none"
      data-senha-de-app
    >
      <li class="flex gap-3 text-base text-n-slate-12">
        <span
          class="grid text-sm font-semibold rounded-full shrink-0 place-items-center size-7 bg-n-alpha-2"
          aria-hidden="true"
        >
          {{ NUMERO[0] }}
        </span>
        <span class="flex flex-col items-start gap-2 pt-0.5">
          {{ $t('CONECTAR_EMAIL.SENHA_DE_APP.PASSO_A') }}
          <a
            v-if="paginaDaSenhaDeApp"
            :href="paginaDaSenhaDeApp"
            target="_blank"
            rel="noopener noreferrer"
            class="inline-flex items-center gap-1.5 px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          >
            {{ $t('CONECTAR_EMAIL.SENHA_DE_APP.ABRIR') }}
            <span class="i-lucide-external-link size-4" aria-hidden="true" />
          </a>
        </span>
      </li>
      <li class="flex gap-3 text-base text-n-slate-12">
        <span
          class="grid text-sm font-semibold rounded-full shrink-0 place-items-center size-7 bg-n-alpha-2"
          aria-hidden="true"
        >
          {{ NUMERO[1] }}
        </span>
        <span class="pt-0.5">{{
          $t('CONECTAR_EMAIL.SENHA_DE_APP.PASSO_B', { app: ctx.app.value })
        }}</span>
      </li>
    </ol>

    <AvisoDaJornada
      v-if="avisoKinghost && !motivo"
      data-aviso-kinghost
      icone="i-lucide-info"
      :titulo="$t('CONECTAR_EMAIL.SENHA.AVISO_KINGHOST.TITULO')"
      :texto="$t('CONECTAR_EMAIL.SENHA.AVISO_KINGHOST.TEXTO')"
    >
      <template #acoes>
        <a
          data-ajuda-kinghost
          :href="AJUDA_DA_KINGHOST"
          target="_blank"
          rel="noopener noreferrer"
          class="inline-flex items-center gap-1.5 px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        >
          {{ $t('CONECTAR_EMAIL.SENHA.AVISO_KINGHOST.ABRIR') }}
          <span class="i-lucide-external-link size-4" aria-hidden="true" />
        </a>
      </template>
    </AvisoDaJornada>

    <form novalidate class="flex flex-col gap-4" @submit.prevent="conectar">
      <template v-if="!emOutraConta">
        <div class="flex items-end gap-2">
          <Input
            v-model="senha"
            data-campo="senha"
            class="[&>p]:!text-sm flex-1"
            :type="mostrar ? 'text' : 'password'"
            custom-input-class="!h-12 !text-base"
            wrap-message
            :label="
              resultado === 'senha_de_app'
                ? $t('CONECTAR_EMAIL.SENHA_DE_APP.CAMPO')
                : $t('CONECTAR_EMAIL.SENHA.CAMPO')
            "
            :message="faltaSenha ? $t('CONECTAR_EMAIL.SENHA.FALTA_SENHA') : ''"
            :message-type="faltaSenha || senhaRecusada ? 'error' : 'info'"
            @update:model-value="faltaSenha = false"
          />
        </div>
        <p
          v-if="!faltaSenha && !senhaRecusada"
          data-dica-da-senha
          class="m-0 -mt-2 text-sm text-n-slate-11"
        >
          {{ dicaDaSenha }}
        </p>
        <button
          type="button"
          data-mostrar-senha
          :aria-pressed="mostrar"
          class="inline-flex items-center self-start gap-1.5 px-1 -mt-2 text-sm font-semibold rounded-lg min-h-11 text-n-slate-11 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="mostrar = !mostrar"
        >
          <span
            class="size-4"
            :class="mostrar ? 'i-lucide-eye-off' : 'i-lucide-eye'"
            aria-hidden="true"
          />
          {{
            mostrar
              ? $t('CONECTAR_EMAIL.SENHA.ESCONDER')
              : $t('CONECTAR_EMAIL.SENHA.MOSTRAR')
          }}
        </button>
      </template>

      <AvisoDaJornada
        v-if="emOutraConta"
        data-motivo="email_ja_conectado"
        alerta
        tom="ambar"
        :titulo="$t('CONECTAR_EMAIL.EM_OUTRA_CONTA.TITULO')"
        :texto="$t('CONECTAR_EMAIL.EM_OUTRA_CONTA.TEXTO')"
      >
        <p data-prazo-da-equipe class="m-0 text-base text-n-slate-12">
          {{ $t('CONECTAR_EMAIL.PRAZO_DA_EQUIPE') }}
        </p>
        <template #acoes>
          <AjudaDoEmail
            principal
            motivo="EM_OUTRA_CONTA"
            :email="ctx.email.value"
            :rotulo="$t('CONECTAR_EMAIL.EM_OUTRA_CONTA.BOTAO')"
          />
          <button
            type="button"
            data-outro-email
            class="px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
            @click="ctx.outroEmail()"
          >
            {{ $t('CONECTAR_EMAIL.EM_OUTRA_CONTA.OUTRO_EMAIL') }}
          </button>
        </template>
      </AvisoDaJornada>
      <AvisoDaJornada
        v-else-if="kinghost"
        data-motivo="kinghost"
        alerta
        :titulo="$t('CONECTAR_EMAIL.ERRO_SENHA.KINGHOST.TITULO')"
        :texto="$t('CONECTAR_EMAIL.ERRO_SENHA.KINGHOST.TEXTO')"
      >
        <template #acoes>
          <a
            data-ajuda-kinghost
            :href="AJUDA_DA_KINGHOST"
            target="_blank"
            rel="noopener noreferrer"
            class="inline-flex items-center gap-1.5 px-1 text-base font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          >
            {{ $t('CONECTAR_EMAIL.SENHA.AVISO_KINGHOST.ABRIR') }}
            <span class="i-lucide-external-link size-4" aria-hidden="true" />
          </a>
          <AjudaDoEmail
            motivo="SENHA"
            :email="ctx.email.value"
            :erro="erroParaAjuda"
          />
        </template>
      </AvisoDaJornada>
      <AvisoDaJornada
        v-else-if="senhaRecusada"
        :data-motivo="motivo"
        alerta
        tom="rubi"
        icone="i-lucide-key-round"
        :titulo="
          senhaDeApp
            ? $t('CONECTAR_EMAIL.SENHA_DE_APP.RECUSOU.TITULO')
            : nome
              ? $t('CONECTAR_EMAIL.ERRO_SENHA.RECUSOU', { nome })
              : $t('CONECTAR_EMAIL.ERRO_SENHA.RECUSOU_SEM_NOME')
        "
      >
        <ul
          v-if="senhaDeApp"
          data-recusou-senha-de-app
          class="flex flex-col gap-1.5 p-0 m-0 list-none text-base text-n-slate-12"
        >
          <li class="flex gap-2">
            <span
              class="mt-2.5 rounded-full shrink-0 size-1.5 bg-n-slate-11"
              aria-hidden="true"
            /><span>{{
              $t('CONECTAR_EMAIL.SENHA_DE_APP.RECUSOU.ITEM_1')
            }}</span>
          </li>
          <li class="flex gap-2">
            <span
              class="mt-2.5 rounded-full shrink-0 size-1.5 bg-n-slate-11"
              aria-hidden="true"
            /><span>{{
              $t('CONECTAR_EMAIL.SENHA_DE_APP.RECUSOU.ITEM_2')
            }}</span>
          </li>
        </ul>
        <ul
          v-else
          class="flex flex-col gap-1.5 p-0 m-0 list-none text-base text-n-slate-12"
        >
          <li class="flex gap-2">
            <span
              class="mt-2.5 rounded-full shrink-0 size-1.5 bg-n-slate-11"
              aria-hidden="true"
            /><span>{{
              nome
                ? $t('CONECTAR_EMAIL.ERRO_SENHA.CONFIRA_SENHA_PROVEDOR', {
                    nome,
                  })
                : $t('CONECTAR_EMAIL.ERRO_SENHA.CONFIRA_SENHA')
            }}</span>
          </li>
          <li class="flex gap-2">
            <span
              class="mt-2.5 rounded-full shrink-0 size-1.5 bg-n-slate-11"
              aria-hidden="true"
            /><span>{{
              nome
                ? $t('CONECTAR_EMAIL.ERRO_SENHA.CONFIRA_TROCAR_PROVEDOR', {
                    nome,
                  })
                : $t('CONECTAR_EMAIL.ERRO_SENHA.CONFIRA_TROCAR')
            }}</span>
          </li>
          <li v-if="ondeLigar" class="flex gap-2" data-ligar-acesso>
            <span
              class="mt-2.5 rounded-full shrink-0 size-1.5 bg-n-slate-11"
              aria-hidden="true"
            /><span>{{
              $t('CONECTAR_EMAIL.ERRO_SENHA.LIGAR_ACESSO', { onde: ondeLigar })
            }}</span>
          </li>
        </ul>
        <template #acoes>
          <AjudaDoEmail
            motivo="SENHA"
            :email="ctx.email.value"
            :erro="erroParaAjuda"
          />
        </template>
      </AvisoDaJornada>
      <AvisoDaJornada
        v-else-if="motivo === 'servidor_recusado'"
        data-motivo="servidor_recusado"
        alerta
        :titulo="$t('CONECTAR_EMAIL.ERRO_SENHA.RECUSADO.TITULO')"
        :texto="$t('CONECTAR_EMAIL.ERRO_SENHA.RECUSADO.TEXTO')"
      >
        <template #acoes>
          <AjudaDoEmail
            motivo="SENHA"
            :email="ctx.email.value"
            :erro="erroParaAjuda"
          />
        </template>
      </AvisoDaJornada>
      <AvisoDaJornada
        v-else-if="motivo === 'entrada_servidor'"
        data-motivo="entrada_servidor"
        alerta
        :titulo="$t('CONECTAR_EMAIL.ERRO_SENHA.SERVIDOR.TITULO')"
        :texto="$t('CONECTAR_EMAIL.ERRO_SENHA.SERVIDOR.TEXTO')"
      >
        <template #acoes>
          <AjudaDoEmail
            motivo="SENHA"
            :email="ctx.email.value"
            :erro="erroParaAjuda"
          />
        </template>
      </AvisoDaJornada>
      <AvisoDaJornada
        v-else-if="motivo === 'saida_servidor' || motivo === 'saida_recusou'"
        :data-motivo="motivo"
        alerta
        :titulo="$t('CONECTAR_EMAIL.ERRO_SENHA.SAIDA.TITULO')"
        :texto="$t('CONECTAR_EMAIL.ERRO_SENHA.SAIDA.TEXTO')"
      >
        <template #acoes>
          <AjudaDoEmail
            motivo="SENHA"
            :email="ctx.email.value"
            :erro="erroParaAjuda"
          />
        </template>
      </AvisoDaJornada>
      <AvisoDaJornada
        v-else-if="motivo"
        :data-motivo="motivo"
        alerta
        :titulo="$t('CONECTAR_EMAIL.ERRO_SENHA.FALHOU.TITULO')"
        :texto="$t('CONECTAR_EMAIL.ERRO_SENHA.FALHOU.TEXTO')"
      >
        <template #acoes>
          <AjudaDoEmail
            motivo="SENHA"
            :email="ctx.email.value"
            :erro="erroParaAjuda"
          />
        </template>
      </AvisoDaJornada>

      <div
        v-if="!emOutraConta"
        class="flex flex-col gap-2 sm:flex-row sm:items-center"
      >
        <BotaoDaJornada
          data-conectar
          tipo="submit"
          seta
          :carregando="conectando"
          :rotulo="$t('CONECTAR_EMAIL.SENHA.CONECTAR')"
        />
        <p
          v-if="conectando"
          role="status"
          class="m-0 text-base text-n-slate-11 sm:ms-2"
        >
          {{ $t('CONECTAR_EMAIL.SENHA.CONECTANDO') }}
        </p>
      </div>

      <details
        v-if="comTecnico"
        data-tecnico
        :open="abertoOTecnico"
        class="group open:rounded-2xl open:bg-n-alpha-1 open:ring-1 open:ring-inset open:ring-n-weak"
        @toggle="abertoOTecnico = $event.target.open"
      >
        <summary
          class="flex items-center gap-2 px-1 text-base underline list-none cursor-pointer w-fit min-h-11 text-n-slate-11 underline-offset-4 rounded-2xl hover:text-n-slate-12 group-open:w-full group-open:px-4 group-open:min-h-12 group-open:font-semibold group-open:no-underline group-open:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11 [&::-webkit-details-marker]:hidden"
        >
          <span
            class="transition i-lucide-chevron-right size-4 group-open:rotate-90 rtl:rotate-180"
            aria-hidden="true"
          />
          {{ $t('CONECTAR_EMAIL.SENHA.TECNICO.TITULO') }}
        </summary>
        <div class="flex flex-col gap-4 px-4 pb-4">
          <p class="m-0 text-sm text-n-slate-11">
            {{ $t('CONECTAR_EMAIL.SENHA.TECNICO.APOIO') }}
          </p>
          <fieldset
            class="grid grid-cols-1 gap-3 p-0 m-0 border-0 sm:grid-cols-[1fr_8rem]"
          >
            <legend class="mb-2 text-sm font-semibold text-n-slate-12">
              {{ $t('CONECTAR_EMAIL.SENHA.TECNICO.ENTRADA') }}
            </legend>
            <Input
              v-model="tecnico.entrada"
              data-campo="imap"
              :label="$t('CONECTAR_EMAIL.SENHA.TECNICO.SERVIDOR')"
            />
            <Input
              v-model="tecnico.portaDeEntrada"
              data-campo="imap-porta"
              type="number"
              :label="$t('CONECTAR_EMAIL.SENHA.TECNICO.PORTA')"
            />
          </fieldset>
          <fieldset
            class="grid grid-cols-1 gap-3 p-0 m-0 border-0 sm:grid-cols-[1fr_8rem]"
          >
            <legend class="mb-2 text-sm font-semibold text-n-slate-12">
              {{ $t('CONECTAR_EMAIL.SENHA.TECNICO.SAIDA') }}
            </legend>
            <Input
              v-model="tecnico.saida"
              data-campo="smtp"
              :label="$t('CONECTAR_EMAIL.SENHA.TECNICO.SERVIDOR')"
            />
            <Input
              v-model="tecnico.portaDeSaida"
              data-campo="smtp-porta"
              type="number"
              :label="$t('CONECTAR_EMAIL.SENHA.TECNICO.PORTA')"
            />
          </fieldset>
          <p class="m-0 text-sm text-n-slate-11">
            {{ $t('CONECTAR_EMAIL.SENHA.TECNICO.LOGIN') }}
          </p>
        </div>
      </details>
    </form>
  </div>
</template>
