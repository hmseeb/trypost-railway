<?php

// Seeds the deployer's account on an empty TryPost install.
//
// Self-hosted TryPost answers /register with 404 unless the visitor holds an
// invite, and upstream's only seeder (UserSeeder) creates admin@trypost.it /
// "password". This uses the same action (App\Actions\User\CreateUser) with the
// deployer's own email and the template-generated password instead.
//
// Guard is the precise empty-state: it does nothing once any user exists, so
// it can never touch a real install's accounts.

declare(strict_types=1);

use App\Actions\User\CreateUser;
use App\Models\User;
use Illuminate\Contracts\Console\Kernel;

require '/var/www/html/vendor/autoload.php';
$app = require '/var/www/html/bootstrap/app.php';
$app->make(Kernel::class)->bootstrap();

$email = trim((string) getenv('TRYPOST_ADMIN_EMAIL'));
$password = (string) getenv('TRYPOST_ADMIN_PASSWORD');
$name = trim((string) getenv('TRYPOST_ADMIN_NAME')) ?: 'Admin';

if ($email === '') {
    fwrite(STDOUT, "[railway-boot] TRYPOST_ADMIN_EMAIL is empty, admin seeding skipped\n");
    exit(0);
}

if (User::query()->exists()) {
    fwrite(STDOUT, "[railway-boot] a user already exists, admin seeding skipped\n");
    exit(0);
}

if (! filter_var($email, FILTER_VALIDATE_EMAIL)) {
    fwrite(STDERR, "[railway-boot] TRYPOST_ADMIN_EMAIL is not a valid email address\n");
    exit(1);
}

if (strlen($password) < 12) {
    fwrite(STDERR, "[railway-boot] TRYPOST_ADMIN_PASSWORD must be at least 12 characters\n");
    exit(1);
}

CreateUser::execute([
    'name' => $name,
    'email' => $email,
    'password' => $password,
    'email_verified_at' => now(),
]);

fwrite(STDOUT, "[railway-boot] admin account created for {$email}\n");
