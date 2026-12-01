<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Role;
use App\Models\User;
use App\Support\Frontend;
use Illuminate\Http\Request;
use Illuminate\Http\RedirectResponse;
use Illuminate\Support\Facades\DB;
use Laravel\Socialite\Facades\Socialite;
use Laravel\Socialite\Two\GoogleProvider;
use Throwable;

/**
 * Registro e inicio de sesión de clientes con Google (Socialite, modo stateless para la SPA).
 * Las cuentas del personal no pueden usar Google.
 */
class GoogleAuthController extends Controller
{
    /** Esquema de la app móvil al que vuelve el callback cuando el flujo nació en la app. */
    private const APP_CALLBACK = 'legrandhotel://auth-callback';

    public function redirect(Request $request): RedirectResponse
    {
        // El origen (web o app) viaja en `state`; Google lo devuelve tal cual al callback.
        $state = $request->query('platform') === 'app' ? 'app' : 'web';

        return $this->google()->with(['state' => $state])->redirect();
    }

    private function google(): GoogleProvider
    {
        $driver = Socialite::driver('google');
        if (! $driver instanceof GoogleProvider) {
            throw new \LogicException('El driver de Socialite "google" no está configurado.');
        }

        return $driver->stateless();
    }

    public function callback(Request $request): RedirectResponse
    {
        $isApp = $request->query('state') === 'app';

        try {
            $googleUser = $this->google()->user();
        } catch (Throwable) {
            return $this->fail($isApp, 'google');
        }

        $user = User::where('google_id', $googleUser->getId())
            ->orWhere('email', $googleUser->getEmail())
            ->first();

        // Google es solo para clientes: el personal entra con su correo y contraseña.
        if ($user && ! $user->hasRole(Role::CLIENT)) {
            return $this->fail($isApp, 'google_personal');
        }

        $user = DB::transaction(function () use ($googleUser, $user) {
            if (! $user) {
                // Primera vez: se crea la cuenta de cliente. El DNI y el teléfono los completa en /completar-registro.
                $user = User::create([
                    'name' => $googleUser->getName() ?: $googleUser->getEmail(),
                    'email' => $googleUser->getEmail(),
                ]);
                $user->forceFill(['google_id' => $googleUser->getId()])->save();
                $user->assignRole(Role::CLIENT);
            }

            if (! $user->google_id) {
                $user->forceFill(['google_id' => $googleUser->getId()])->save();
            }

            // Google ya verificó el correo.
            if (! $user->hasVerifiedEmail()) {
                $user->markEmailAsVerified();
            }

            return $user;
        });

        $token = AuthController::issueToken($user, 'google');
        $expires = urlencode((string) $token['expires_at']);

        if ($isApp) {
            // A la app el token va en la query de un esquema propio (lo intercepta la app, no un servidor).
            return redirect()->away(self::APP_CALLBACK."?token={$token['token']}&expires_at={$expires}");
        }

        // A la web el token va en el fragmento (#): no se envía al servidor ni queda en logs de acceso.
        $frontend = Frontend::url();

        return redirect()->away("{$frontend}/auth/callback#token={$token['token']}&expires_at={$expires}");
    }

    /** Vuelve a la web o a la app con un error en la URL, según de dónde nació el flujo. */
    private function fail(bool $isApp, string $error): RedirectResponse
    {
        if ($isApp) {
            return redirect()->away(self::APP_CALLBACK."?error={$error}");
        }

        return redirect()->away(Frontend::url()."/login?error={$error}");
    }
}
